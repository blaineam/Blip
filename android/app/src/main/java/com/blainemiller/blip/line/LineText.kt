package com.blainemiller.blip.line

import com.blainemiller.blip.L
import com.blainemiller.blip.core.LineFinding
import com.blainemiller.blip.core.LineReport
import com.blainemiller.blip.core.LineTcp
import com.blainemiller.blip.core.LineUdp
import java.util.Locale

/**
 * Everything the Line Test says in words, in the UI language. The core's verdict is English; this
 * rebuilds each reason from the measured numbers so a German or Japanese screen isn't half
 * English. A finding code it doesn't know falls back to the core's own sentence.
 */
object LineText {
    fun gbit(mbps: Double): String = if (mbps >= 1000) String.format(Locale.getDefault(), "%.1f Gbit/s", mbps / 1000)
    else String.format(Locale.getDefault(), "%.0f Mbit/s", mbps)

    fun title(r: LineReport): String = when (r.overall) {
        "pass" -> L.tf("Qualified for %@", r.targetLabel)
        "fail" -> L.tf("Not qualified for %@", r.targetLabel)
        "hostLimited" -> if (r.link?.usbLimitMbps != null && hostLimitIsUsb(r)) L.t("Limited by this device's USB port") else L.t("Line clean, host-limited")
        else -> L.t("Marginal")
    }

    private fun hostLimitIsUsb(r: LineReport) = r.findings.any { it.code.startsWith("throughput.") && it.message.contains("USB connection") }

    fun phase(phase: String): String = when (phase) {
        "link" -> L.t("Checking the link…")
        "latency" -> L.t("Measuring latency…")
        "download" -> L.t("Download")
        "upload" -> L.t("Upload")
        "udpup" -> L.t("UDP upload")
        "udpdown" -> L.t("UDP download")
        else -> ""
    }

    fun target(t: String) = t.uppercase()

    private fun dir(code: String) = if (code.endsWith("down")) L.t("Download") else L.t("Upload")

    private fun tcp(r: LineReport, code: String): LineTcp? = if (code.endsWith("down")) r.down else r.up
    private fun udp(r: LineReport, code: String): LineUdp? = if (code.endsWith("down")) r.udpDown else r.udpUp

    private fun pct(v: Double, digits: Int) = String.format(Locale.getDefault(), "%.${digits}f", v)

    /** One finding as a sentence in the UI language. */
    fun reason(r: LineReport, f: LineFinding): String {
        val c = f.code
        val sev = f.severity
        val link = r.link
        return when {
            c == "link.medium" -> L.t("This ran over Wi-Fi, so it says nothing about a cable run. Plug in by Ethernet.")
            c == "link.usb" -> L.tf("The adapter is on a USB link limited to about %@.", gbit((link?.usbLimitMbps ?: 480).toDouble()))
            c == "link.speed" && f.category == "info" -> L.t("Android doesn't expose this connection's negotiated speed, so the verdict leans on measured throughput, retransmits and loss.")
            c == "link.speed" && sev == "fail" -> L.tf(
                "The link negotiated %@, below the %@ target. A marginal cable or port makes both ends fall back to a slower speed.",
                gbit((link?.speedMbps ?: 0).toDouble()), r.targetLabel,
            )
            c == "link.speed" -> L.tf("The link negotiated %@.", gbit((link?.speedMbps ?: 0).toDouble()))
            c == "link.duplex" && f.category == "info" -> ""
            c == "link.duplex" && sev == "fail" -> L.t("The link negotiated half duplex, usually a bad cable or a forced setting.")
            c == "link.duplex" -> L.t("Full duplex.")
            c.startsWith("tcp.retransmits.") -> {
                val t = tcp(r, c)
                val n = t?.retransmits
                val p = t?.retransmitPct
                when {
                    n == null || p == null -> L.tf("%@: retransmits weren't reported by this network stack.", dir(c))
                    sev == "fail" -> L.tf("%@: %@% of TCP segments were retransmitted (%@). The line is losing frames, typical of a bad cable or connector.", dir(c), pct(p, 2), n)
                    sev == "warn" -> L.tf("%@: %@% of TCP segments were retransmitted (%@). The line is dropping or corrupting some frames.", dir(c), pct(p, 2), n)
                    else -> L.tf("%@: %@ retransmits, clean.", dir(c), n)
                }
            }
            c == "latency.loss" -> r.latency?.let {
                if (it.lost == 0) L.tf("%@ latency probes, none lost.", it.sent)
                else L.tf("%@ of %@ latency probes were lost (%@%).", it.lost, it.sent, pct(it.lossPct, 1))
            } ?: f.message
            c == "latency.p99" -> r.latency?.p99Ms?.let {
                if (sev == "pass") L.tf("Latency p99 %@ ms.", pct(it, 2)) else L.tf("Latency p99 %@ ms is high for a LAN.", pct(it, 1))
            } ?: f.message
            c.startsWith("stability.") -> if (sev == "pass") L.tf("%@: steady throughput, no dips.", dir(c))
            else L.tf("%@: throughput collapsed for a few seconds (the link is flapping or renegotiating).", dir(c))
            c.startsWith("udp.loss.") -> udp(r, c)?.let { u ->
                when {
                    f.category == "host" -> L.tf("%@: %@% UDP loss while TCP, latency and the link are clean. Likely a receive-buffer or CPU limit on one device, not the cable.", dir(c), pct(u.lossPct, 2))
                    sev == "fail" -> L.tf("%@: %@% UDP loss at %@ offered. The line is dropping packets.", dir(c), pct(u.lossPct, 2), gbit(u.offeredMbps))
                    else -> L.tf("%@: UDP loss %@% at %@.", dir(c), pct(u.lossPct, 3), gbit(u.offeredMbps))
                }
            } ?: f.message
            c.startsWith("udp.jitter.") -> udp(r, c)?.let { u ->
                if (sev == "pass") L.tf("%@: UDP jitter %@ ms.", dir(c), pct(u.jitterMs, 3))
                else L.tf("%@: UDP jitter %@ ms is high for a LAN.", dir(c), pct(u.jitterMs, 2))
            } ?: f.message
            c.startsWith("throughput.") -> tcp(r, c)?.let { t ->
                val need = gbit(targetFloor(r.target))
                val usb = f.message.contains("USB connection")
                when {
                    sev == "pass" -> L.tf("%@: %@ (needs %@).", dir(c), gbit(t.mbps), need)
                    usb -> L.tf("%@: %@, short of %@. This device's USB connection is the ceiling, not the cable. Use a USB 3 port and adapter.", dir(c), gbit(t.mbps), need)
                    f.message.contains("below target because the link negotiated") -> L.tf("%@: %@, short of %@ because the link only negotiated a lower speed.", dir(c), gbit(t.mbps), need)
                    f.category == "host" -> L.tf("%@: %@, short of %@. The line is clean, so this is the host or server (CPU, buffers, offload), not the cable.", dir(c), gbit(t.mbps), need)
                    else -> L.tf("%@: %@, short of %@, alongside line errors.", dir(c), gbit(t.mbps), need)
                }
            } ?: f.message
            else -> f.message
        }
    }

    /** The lowest TCP throughput that passes: 90% of 94% of the line rate. */
    fun targetFloor(target: String): Double = targetMbps(target) * 0.94 * 0.90

    fun targetMbps(target: String): Double = when (target.lowercase()) {
        "1g" -> 1000.0
        "2.5g" -> 2500.0
        "5g" -> 5000.0
        else -> 10000.0
    }

    /** The reasons worth showing, worst first. Passing checks are kept (they are the proof). */
    fun reasons(r: LineReport): List<Pair<LineFinding, String>> = r.findings
        .map { it to reason(r, it) }
        .filter { it.second.isNotBlank() }

    fun linkBadge(r: LineReport): String {
        val l = r.link ?: return L.t("Link unknown")
        return when {
            l.wifi -> L.t("Wi-Fi")
            l.speedMbps != null -> gbit(l.speedMbps.toDouble()) + if (l.fullDuplex == true) " · " + L.t("full duplex") else ""
            else -> L.t("Link speed unreadable")
        }
    }

    fun ms(v: Double?): String = v?.let { String.format(Locale.getDefault(), "%.2f ms", it) } ?: "—"

    fun lossText(v: Double?): String = v?.let { String.format(Locale.getDefault(), "%.3f%%", it) } ?: "—"

    /** The plain-text report. No server address, hostname, interface name or MAC; the label is the
     *  person's own words, added only when they typed one. */
    fun report(r: LineReport, label: String, date: String): String = buildString {
        appendLine("Blip — " + L.t("Line Test"))
        if (label.isNotBlank()) appendLine(label.trim())
        appendLine(date)
        appendLine()
        appendLine(title(r))
        appendLine(L.tf("Target %@", r.targetLabel) + " · " + linkBadge(r))
        appendLine()
        r.down?.let { appendLine(L.t("Download") + ": " + gbit(it.mbps)) }
        r.up?.let { appendLine(L.t("Upload") + ": " + gbit(it.mbps)) }
        r.latency?.let { appendLine(L.t("Latency") + ": " + ms(it.avgMs) + " · " + L.t("Jitter") + " " + ms(it.jitterMs)) }
        r.worstLossPct?.let { appendLine(L.t("Loss") + ": " + lossText(it)) }
        appendLine()
        for ((f, text) in reasons(r)) appendLine(marker(f.severity) + " " + text)
    }.trimEnd()

    private fun marker(severity: String) = when (severity) {
        "fail" -> "✗"
        "warn" -> "!"
        else -> "✓"
    }
}
