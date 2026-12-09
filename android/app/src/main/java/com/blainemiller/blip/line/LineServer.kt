package com.blainemiller.blip.line

import org.json.JSONObject

/** The iperf3 server's address as typed: "host", "host:5201", "[fe80::1]:5201" or a bare IPv6. */
data class LineServer(val host: String, val port: Int = DEFAULT_PORT) {
    /** What the field shows and the recents store: the port only when it isn't the default. */
    val text: String
        get() = when {
            port != DEFAULT_PORT -> if (':' in host) "[$host]:$port" else "$host:$port"
            else -> host
        }

    companion object {
        const val DEFAULT_PORT = 5201
        const val MAX_RECENT = 5

        fun parse(input: String): LineServer? {
            val s = input.trim()
            if (s.isEmpty() || s.any { it.isWhitespace() || it == '/' }) return null
            if (s.startsWith("[")) {
                val end = s.indexOf(']')
                if (end < 2) return null
                val host = s.substring(1, end)
                val rest = s.substring(end + 1)
                return when {
                    rest.isEmpty() -> LineServer(host)
                    rest.startsWith(":") -> port(rest.drop(1))?.let { LineServer(host, it) }
                    else -> null
                }
            }
            val colons = s.count { it == ':' }
            if (colons > 1) return LineServer(s) // a bare IPv6 address
            if (colons == 1) {
                val host = s.substringBefore(':')
                val p = port(s.substringAfter(':')) ?: return null
                return host.takeIf { it.isNotEmpty() }?.let { LineServer(it, p) }
            }
            return LineServer(s)
        }

        private fun port(s: String) = s.toIntOrNull()?.takeIf { it in 1..65535 }

        /** Most recent first, no repeats (case-insensitive), at most [MAX_RECENT]. */
        fun remember(recent: List<String>, server: String): List<String> {
            val s = server.trim()
            if (s.isEmpty()) return recent
            return (listOf(s) + recent.filterNot { it.equals(s, true) }).take(MAX_RECENT)
        }
    }
}

/** What a run is asked to do, built into the bridge's JSON input. */
data class LineOptions(
    val target: String = "10g",
    /** "quick", "sustained" or seconds. */
    val duration: String = "quick",
    val streams: Int = 4,
)

fun lineInput(server: LineServer, options: LineOptions, facts: LinkFacts): String = JSONObject().apply {
    put("host", server.host)
    put("port", server.port)
    put("target", options.target)
    put("duration", options.duration)
    put("streams", options.streams.coerceIn(1, 16))
    put("wifi", facts.kind == LinkKind.WIFI)
    put("interface", facts.interfaceName.ifBlank { "network" })
    facts.speedMbps?.let { put("linkSpeedMbps", it) }
    facts.fullDuplex?.let { put("fullDuplex", it) }
    facts.usbLimitMbps?.let { put("usbLimitMbps", it) }
}.toString()
