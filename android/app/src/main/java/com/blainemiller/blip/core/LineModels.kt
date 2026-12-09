package com.blainemiller.blip.core

import org.json.JSONArray
import org.json.JSONObject

// Typed views of the Line Test JSON from the native core (`Native.lineState`). Report fields keep
// blip-core's serde names (snake_case); live state is the bridge's camelCase. A missing number is
// null, never zero: "not reported" and "none" mean different things on a cable test.

private fun JSONObject.num(key: String): Double? =
    if (!has(key) || isNull(key)) null else optDouble(key).takeIf { !it.isNaN() }

private fun JSONObject.str(key: String): String? = if (!has(key) || isNull(key)) null else optString(key)

private fun JSONObject.flag(key: String): Boolean? = if (!has(key) || isNull(key)) null else optBoolean(key)

private fun JSONArray?.doubles(): List<Double> = if (this == null) emptyList() else List(length()) { optDouble(it) }

data class LineLink(
    val interfaceName: String,
    val speedMbps: Long?,
    val fullDuplex: Boolean?,
    val wifi: Boolean,
    val usbLimitMbps: Long?,
)

data class LineTcp(val mbps: Double, val bytes: Long, val streams: Int, val retransmits: Long?, val intervals: List<Double>) {
    /** Retransmitted segments as a percentage of those sent (1448-byte payloads); null = not reported. */
    val retransmitPct: Double?
        get() = retransmits?.let { r -> val segments = bytes / 1448.0; if (segments <= 0) 0.0 else r / segments * 100 }
}

data class LineUdp(val offeredMbps: Double, val mbps: Double, val packets: Long, val lost: Long, val jitterMs: Double) {
    val lossPct: Double get() = if (packets + lost == 0L) 0.0 else lost * 100.0 / (packets + lost)
}

data class LineLatency(
    val sent: Int,
    val lost: Int,
    val minMs: Double?,
    val avgMs: Double?,
    val p99Ms: Double?,
    val jitterMs: Double?,
) {
    val lossPct: Double get() = if (sent == 0) 0.0 else lost * 100.0 / sent
}

data class LineFinding(val category: String, val severity: String, val code: String, val message: String)

data class LineReport(
    val host: String,
    val tcpSecs: Int,
    val udpSecs: Int,
    val streams: Int,
    /** "1g", "2.5g", "5g" or "10g". */
    val target: String,
    val link: LineLink?,
    val latency: LineLatency?,
    val down: LineTcp?,
    val up: LineTcp?,
    val udpDown: LineUdp?,
    val udpUp: LineUdp?,
    val notes: List<String>,
    /** "pass", "hostLimited", "warn" or "fail". */
    val overall: String,
    val title: String,
    val findings: List<LineFinding>,
) {
    val targetLabel: String get() = targetLabel(target)

    /** The worst UDP loss, or the ping loss when UDP didn't run; null = neither was measured. */
    val worstLossPct: Double?
        get() = listOfNotNull(udpDown?.lossPct, udpUp?.lossPct).maxOrNull() ?: latency?.lossPct

    companion object {
        fun targetLabel(t: String) = t.uppercase()

        fun parse(o: JSONObject): LineReport {
            val m = o.getJSONObject("measurements")
            val v = o.getJSONObject("verdict")
            val fs = v.optJSONArray("findings")
            return LineReport(
                host = o.optString("host"),
                tcpSecs = o.optInt("tcp_secs"),
                udpSecs = o.optInt("udp_secs"),
                streams = o.optInt("streams"),
                target = m.optString("target", "10g"),
                link = m.optJSONObject("link")?.let {
                    LineLink(
                        it.optString("interface"), it.num("speed_mbps")?.toLong(), it.flag("full_duplex"),
                        it.optBoolean("wifi"), it.num("usb_limit_mbps")?.toLong(),
                    )
                },
                latency = m.optJSONObject("latency")?.let {
                    LineLatency(
                        it.optInt("sent"), it.optInt("lost"), it.num("min_ms"), it.num("avg_ms"), it.num("p99_ms"),
                        it.num("jitter_ms"),
                    )
                },
                down = m.optJSONObject("down")?.let(::tcp),
                up = m.optJSONObject("up")?.let(::tcp),
                udpDown = m.optJSONObject("udp_down")?.let(::udp),
                udpUp = m.optJSONObject("udp_up")?.let(::udp),
                notes = m.optJSONArray("notes")?.let { a -> List(a.length()) { a.getString(it) } } ?: emptyList(),
                overall = v.optString("overall"),
                title = v.optString("title"),
                findings = if (fs == null) emptyList() else List(fs.length()) {
                    val f = fs.getJSONObject(it)
                    LineFinding(f.optString("category"), f.optString("severity"), f.optString("code"), f.optString("message"))
                },
            )
        }

        private fun tcp(o: JSONObject) = LineTcp(
            o.optDouble("mbps"), o.optLong("bytes"), o.optInt("streams"), o.num("retransmits")?.toLong(),
            o.optJSONArray("intervals").doubles(),
        )

        private fun udp(o: JSONObject) = LineUdp(
            o.optDouble("offered_mbps"), o.optDouble("mbps"), o.optLong("packets"), o.optLong("lost"), o.optDouble("jitter_ms"),
        )
    }
}

data class LineState(
    val running: Boolean = false,
    /** idle, link, latency, download, upload, udpup, udpdown or done. */
    val phase: String = "idle",
    val liveMbps: Double = 0.0,
    val down: List<Double> = emptyList(),
    val up: List<Double> = emptyList(),
    val report: LineReport? = null,
    val error: String? = null,
) {
    companion object {
        fun parse(text: String): LineState {
            val o = JSONObject(text)
            return LineState(
                running = o.optBoolean("running"),
                phase = o.optString("phase", "idle"),
                liveMbps = o.optDouble("liveMbps", 0.0),
                down = o.optJSONArray("down").doubles(),
                up = o.optJSONArray("up").doubles(),
                report = o.optJSONObject("report")?.let(LineReport::parse),
                error = o.str("error"),
            )
        }
    }
}
