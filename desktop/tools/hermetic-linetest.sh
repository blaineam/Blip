#!/bin/bash
# Hermetic line-test gate: no cable, NAS or router. Runs the real runner + verdict against a real
# stock `iperf3 -s` across a veth pair between two network namespaces, shaped with `tc netem`.
#
#   sudo BIN=<path to the hermetic_linetest test binary> desktop/tools/hermetic-linetest.sh
#
# Needs root (netns, tc), iperf3 and iproute2. Every scenario asserts the verdict and the findings
# it must (and must not) raise. Exits non-zero on the first scenario that doesn't match.
set -u
: "${BIN:?path to the hermetic_linetest test binary}"
S=bl-srv; C=bl-c; P=bl-s; CIP=10.99.0.1; SIP=10.99.0.2; PORT=5201
fails=0

cleanup() { pkill -f "iperf3 -s -p $PORT" 2>/dev/null; ip netns del $S 2>/dev/null; ip link del $C 2>/dev/null; true; }
trap cleanup EXIT
cleanup
ip netns add $S
ip link add $C type veth peer name $P
ip link set $P netns $S
ip addr add $CIP/24 dev $C; ip link set $C up
ip netns exec $S ip addr add $SIP/24 dev $P
ip netns exec $S ip link set $P up
ip netns exec $S ip link set lo up
ip netns exec $S iperf3 -s -p $PORT -D --logfile /tmp/bl-iperf3.log
sleep 1
ping -c1 -W2 $SIP >/dev/null || { echo "veth pair isn't passing traffic"; exit 1; }

shape() { # shape "<netem args>" — applied to both ends so both directions see it ("" clears)
    if [ -z "$1" ]; then
        tc qdisc del dev $C root 2>/dev/null; ip netns exec $S tc qdisc del dev $P root 2>/dev/null
    else
        tc qdisc replace dev $C root netem $1 || exit 2
        ip netns exec $S tc qdisc replace dev $P root netem $1 || exit 2
    fi
}

scenario() { # name netem target expect codes clean iface_speed
    local name=$1 netem=$2 target=$3 expect=$4 codes=$5 clean=$6 speed=${7:-10000}
    echo "=== $name  (netem: ${netem:-none}, target $target, expect $expect)"
    shape "$netem"
    sleep 2
    if BLIP_HERMETIC=1 BLIP_HERMETIC_SERVER=$SIP:$PORT BLIP_HERMETIC_TARGET=$target \
        BLIP_HERMETIC_IFACE=$C:$CIP:$speed BLIP_HERMETIC_EXPECT=$expect BLIP_HERMETIC_CODES=$codes \
        BLIP_HERMETIC_CLEAN=$clean "$BIN" scripted_link --exact --nocapture --test-threads=1 2>&1 | tee /tmp/bl-scn.out | grep -E "overall=|^\s+\[(Fail|Warn)\]|test result"; then :; fi
    if grep -q "test result: ok. 1 passed" /tmp/bl-scn.out; then echo "PASS: $name"; else echo "FAIL: $name"; sed -n 1,40p /tmp/bl-scn.out; fails=$((fails+1)); fi
    shape ""
    sleep 2
}

# 1. A clean virtual link at 1G: Qualified, nothing lost, link speed as the veth negotiates it.
scenario "clean link, 1G" "" 1g pass "" "tcp.,udp.,latency.,stability.,link."
# 2. Negotiated below target: the link finding fails even though the traffic is clean.
scenario "negotiated 1G for a 10G target" "" 10g fail "link.speed" "tcp.retransmits,udp.loss" 1000
# 3. Packet loss: retransmits, UDP loss and a throughput shortfall must all show, and fail the line.
scenario "2% loss" "loss 2%" 1g fail "tcp.retransmits.down,udp.loss.down,throughput.down" ""
# 4. Rate-limited far below the target.
scenario "rate limited to 200 Mbit/s" "rate 200mbit limit 2000" 1g fail "throughput.down,throughput.up" ""
# 5. Heavy delay jitter: UDP jitter shows.
scenario "40 ms +- 30 ms jitter" "delay 40ms 30ms" 1g fail "udp.jitter.down" ""

echo
[ $fails -eq 0 ] && echo "hermetic line-test gate: all scenarios passed" || { echo "hermetic line-test gate: $fails scenario(s) failed"; exit 1; }
