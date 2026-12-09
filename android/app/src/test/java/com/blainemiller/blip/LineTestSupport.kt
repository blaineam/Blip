package com.blainemiller.blip

import com.blainemiller.blip.core.LineReport
import org.json.JSONObject

/** A Line Test report as the native core serialises it (blip-core `linetest::Report`). */
object LineFixtures {
    fun tcp(mbps: Double, retransmits: Long? = 0, bytes: Long = 1_000_000_000L) =
        """{"mbps":$mbps,"bytes":$bytes,"streams":4,"retransmits":${retransmits ?: "null"},"intervals":[$mbps,$mbps,$mbps],"client_cpu_pct":null,"server_cpu_pct":null}"""

    fun udp(lossPct: Double, jitter: Double = 0.02) =
        """{"offered_mbps":500.0,"mbps":499.0,"packets":${100000 - (lossPct * 1000).toLong()},"lost":${(lossPct * 1000).toLong()},"out_of_order":0,"jitter_ms":$jitter,"rcvbuf_bytes":8388608}"""

    fun finding(category: String, severity: String, code: String, message: String) =
        """{"category":"$category","severity":"$severity","code":"$code","message":"$message"}"""

    fun report(
        overall: String = "pass",
        title: String = "Qualified for 10G",
        target: String = "10g",
        link: String = """{"interface":"eth0","speed_mbps":10000,"full_duplex":true,"wifi":false,"usb_limit_mbps":null}""",
        down: String = tcp(9400.0),
        up: String = tcp(9300.0),
        findings: List<String> = listOf(
            finding("link", "pass", "link.speed", "eth0 negotiated 10.0 Gbit/s."),
            finding("cable", "pass", "tcp.retransmits.down", "download: 0 retransmits."),
            finding("host", "pass", "throughput.down", "download: 9.4 Gbit/s (needs 8.5 Gbit/s)."),
        ),
    ): LineReport = LineReport.parse(
        JSONObject(
            """{"host":"192.168.1.50","port":5201,"tcp_secs":10,"udp_secs":5,"streams":4,
            "measurements":{"target":"$target","link":$link,
              "latency":{"sent":100,"lost":0,"min_ms":0.2,"avg_ms":0.31,"p50_ms":0.3,"p95_ms":0.4,"p99_ms":0.5,"max_ms":0.9,"jitter_ms":0.05},
              "down":$down,"up":$up,"udp_down":${udp(0.0)},"udp_up":${udp(0.0)},"notes":[]},
            "verdict":{"overall":"$overall","title":"$title","findings":[${findings.joinToString(",")}]}}""",
        ),
    )
}
