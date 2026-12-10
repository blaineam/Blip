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
start_server() { # a fresh stock server per scenario: a test the client abandoned can leave one busy
    pkill -f "iperf3 -s -p $PORT" 2>/dev/null; sleep 0.5
    ip netns exec $S iperf3 -s -p $PORT -D --logfile /tmp/bl-iperf3.log
    sleep 1
}
start_server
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
    start_server
    shape "$netem"
    sleep 2
    if BLIP_HERMETIC=1 BLIP_HERMETIC_SERVER=$SIP:$PORT BLIP_HERMETIC_TARGET=$target \
        BLIP_HERMETIC_IFACE=$C:$CIP:$speed BLIP_HERMETIC_EXPECT=$expect BLIP_HERMETIC_CODES=$codes \
        BLIP_HERMETIC_CLEAN=$clean "$BIN" scripted_link --exact --nocapture --test-threads=1 2>&1 | tee /tmp/bl-scn.out | grep -E "overall=|^\s+\[(Fail|Warn)\]|test result"; then :; fi
    if grep -q "test result: ok. 1 passed" /tmp/bl-scn.out; then echo "PASS: $name"; else echo "FAIL: $name"; sed -n 1,40p /tmp/bl-scn.out; fails=$((fails+1)); fi
    shape ""
    sleep 2
}

# 1. A clean virtual link, link media reported as the veth's 10G: Qualified at 1G and at 10G
#    (veth moves well over the 8.46 Gbit/s floor), nothing lost, nothing flagged.
scenario "clean link, 1G target" "" 1g pass "" "tcp.,udp.,latency.,stability.,link.,throughput."
scenario "clean link, 10G target" "" 10g pass "" "tcp.,udp.,latency.,stability.,link.,throughput."
# 2. Negotiated below target: the link finding fails even though the traffic is clean.
scenario "negotiated 1G for a 10G target" "" 10g fail "link.speed" "tcp.retransmits,udp.loss" 1000
# 3. Packet loss: retransmits and UDP loss show in both directions and fail the line (the veth is
#    so fast that throughput stays above the 1G floor even at 2% loss, so no throughput finding).
scenario "2% loss" "loss 2%" 1g fail "tcp.retransmits.down,tcp.retransmits.up,udp.loss.down,udp.loss.up" ""
# 4. Rate limited far below the target with no loss: the line is clean, so the shortfall is read as
#    the host/server's (the verdict can't tell a policer from a slow host), never as a bad cable.
scenario "rate limited to 200 Mbit/s" "rate 200mbit limit 20000" 1g hostLimited "throughput.down,throughput.up" "tcp.retransmits,udp.loss,link."
# 5. Heavy delay jitter: UDP jitter and latency warn, drops fail the line, throughput collapses.
scenario "40 ms +- 30 ms jitter" "delay 40ms 30ms" 1g fail "udp.loss.down,udp.jitter.down,latency.p99,throughput.down" ""

echo
[ $fails -eq 0 ] && echo "hermetic line-test gate: all scenarios passed" || { echo "hermetic line-test gate: $fails scenario(s) failed"; exit 1; }
