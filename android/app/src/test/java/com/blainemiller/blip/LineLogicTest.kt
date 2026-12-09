package com.blainemiller.blip

import com.blainemiller.blip.core.LineState
import com.blainemiller.blip.line.LineOptions
import com.blainemiller.blip.line.LineServer
import com.blainemiller.blip.line.LineText
import com.blainemiller.blip.line.LinkFacts
import com.blainemiller.blip.line.LinkKind
import com.blainemiller.blip.line.LinkProbe
import com.blainemiller.blip.line.NetCandidate
import com.blainemiller.blip.line.ShareCard
import com.blainemiller.blip.line.lineInput
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Locale

class LineLogicTest {
    private fun load(locale: Locale) = L.load(JSONObject(File("src/main/assets/strings.json").readText()), locale)

    @Test
    fun serverAddressParsing() {
        assertEquals(LineServer("nas.local"), LineServer.parse(" nas.local "))
        assertEquals(LineServer("10.0.0.10", 5202), LineServer.parse("10.0.0.10:5202"))
        assertEquals(LineServer("fe80::1", 5201), LineServer.parse("[fe80::1]"))
        assertEquals(LineServer("fe80::1", 7000), LineServer.parse("[fe80::1]:7000"))
        assertEquals(LineServer("fe80::1"), LineServer.parse("fe80::1"))
        assertNull(LineServer.parse(""))
        assertNull(LineServer.parse("a b"))
        assertNull(LineServer.parse("host:99999"))
        assertNull(LineServer.parse("host:x"))
        assertNull(LineServer.parse(":5201"))
        assertNull(LineServer.parse("[::1"))
        assertNull(LineServer.parse("http://nas"))
        assertEquals("10.0.0.10", LineServer("10.0.0.10").text)
        assertEquals("10.0.0.10:5202", LineServer("10.0.0.10", 5202).text)
        assertEquals("[fe80::1]:7000", LineServer("fe80::1", 7000).text)
    }

    @Test
    fun recentServersAreDedupedAndCapped() {
        var r = emptyList<String>()
        for (s in listOf("a", "b", "c", "d", "e", "f")) r = LineServer.remember(r, s)
        assertEquals(listOf("f", "e", "d", "c", "b"), r)
        assertEquals(listOf("c", "f", "e", "d", "b"), LineServer.remember(r, "c"))
        assertEquals(listOf("D", "f", "e", "c", "b"), LineServer.remember(r, "D"))
        assertEquals(r, LineServer.remember(r, "  "))
    }

    @Test
    fun bridgeInputCarriesTheLinkFacts() {
        val facts = LinkFacts(LinkKind.ETHERNET, "eth0", speedMbps = 1000, fullDuplex = true, usbLimitMbps = 480)
        val j = JSONObject(lineInput(LineServer("nas", 5202), LineOptions("2.5g", "sustained", 99), facts))
        assertEquals("nas", j.getString("host"))
        assertEquals(5202, j.getInt("port"))
        assertEquals("2.5g", j.getString("target"))
        assertEquals(16, j.getInt("streams"))
        assertEquals(false, j.getBoolean("wifi"))
        assertEquals(1000, j.getInt("linkSpeedMbps"))
        assertEquals(480, j.getInt("usbLimitMbps"))
        // Unknown stays absent: never zero.
        val wifi = JSONObject(lineInput(LineServer("nas"), LineOptions(), LinkFacts(LinkKind.WIFI, "wlan0")))
        assertTrue(wifi.getBoolean("wifi"))
        assertFalse(wifi.has("linkSpeedMbps") || wifi.has("fullDuplex") || wifi.has("usbLimitMbps"))
    }

    private fun ip(s: String) = java.net.InetAddress.getByName(s).address
    private fun net(id: Long, kind: LinkKind, name: String, addr: String, prefix: Int) =
        NetCandidate(id, kind, name, listOf(ip(addr) to prefix))

    @Test
    fun theWiredNetworkIsChosenEvenWhenWifiIsDefault() {
        val wifi = net(1, LinkKind.WIFI, "wlan0", "192.168.1.20", 24)
        val eth = net(2, LinkKind.ETHERNET, "eth0", "10.0.0.5", 24)
        // The server's subnet decides first.
        assertEquals(wifi, LinkProbe.pick(listOf(eth, wifi), ip("192.168.1.9"), activeId = 2))
        assertEquals(eth, LinkProbe.pick(listOf(wifi, eth), ip("10.0.0.10"), activeId = 1))
        // Off any subnet (a routed server): still the wired network, not the Wi-Fi default.
        assertEquals(eth, LinkProbe.pick(listOf(wifi, eth), ip("172.16.0.9"), activeId = 1))
        // No wired network: the one Android is using.
        assertEquals(wifi, LinkProbe.pick(listOf(wifi), null, activeId = 1))
        assertNull(LinkProbe.pick(emptyList(), null, null))
    }

    @Test
    fun subnetMath() {
        assertTrue(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.0.200"), 24))
        assertFalse(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.1.5"), 24))
        assertTrue(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.1.5"), 16))
        assertTrue(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.1.5"), 23))
        assertFalse(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.2.5"), 23))
        assertFalse(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("fe80::1"), 24))
        assertFalse(LinkProbe.sameSubnet(ip("10.0.0.5"), ip("10.0.0.5"), 0))
    }

    @Test
    fun sysfsAndUsbReadings() {
        assertEquals(2500L, LinkProbe.parseSpeed("2500\n"))
        assertNull(LinkProbe.parseSpeed("-1"))
        assertNull(LinkProbe.parseSpeed(null))
        assertNull(LinkProbe.parseSpeed("fast"))
        assertEquals(true, LinkProbe.parseDuplex("full\n"))
        assertEquals(false, LinkProbe.parseDuplex("half"))
        assertNull(LinkProbe.parseDuplex("unknown"))
        // USB 2.0 buses top out near 480 Mbit/s; 3.x is not a limit for gigabit-class targets.
        assertEquals(480L, LinkProbe.usbLimit("2.00"))
        assertEquals(480L, LinkProbe.usbLimit(" 2.10\n"))
        assertNull(LinkProbe.usbLimit("3.00"))
        assertNull(LinkProbe.usbLimit(null))
        assertNull(LinkProbe.usbLimit("x"))
    }

    @Test
    fun liveStateAndReportParse() {
        val json = """{"running":true,"phase":"upload","liveMbps":812.5,"curve":[1.0],"down":[900.0,910.0],"up":[800.0],"report":null,"error":null}"""
        val s = LineState.parse(json)
        assertTrue(s.running)
        assertEquals("upload", s.phase)
        assertEquals(listOf(900.0, 910.0), s.down)
        assertEquals(null, s.report)
        val r = LineFixtures.report()
        assertEquals(10000L, r.link!!.speedMbps)
        assertEquals(0.0, r.down!!.retransmitPct!!, 0.0)
        assertEquals(3, r.down.intervals.size)
        assertEquals(0.0, r.worstLossPct!!, 0.0)
        // A missing retransmit count is unknown, not zero.
        assertNull(LineFixtures.report(down = LineFixtures.tcp(900.0, retransmits = null)).down!!.retransmitPct)
    }

    @Test
    fun titlesAndReasonsFollowTheLanguage() {
        load(Locale.US)
        assertEquals("Qualified for 10G", LineText.title(LineFixtures.report()))
        assertEquals("Marginal", LineText.title(LineFixtures.report(overall = "warn", title = "Marginal")))
        assertEquals("Not qualified for 10G", LineText.title(LineFixtures.report(overall = "fail", title = "Not qualified for 10G")))
        load(Locale.GERMANY)
        val german = LineText.title(LineFixtures.report())
        assertFalse(german.startsWith("Qualified"))
        // Reasons are rebuilt from the numbers in the UI language, not echoed from the English core.
        val r = LineFixtures.report()
        val reasons = LineText.reasons(r).map { it.second }
        assertTrue(reasons.isNotEmpty())
        assertTrue(reasons.none { it == "eth0 negotiated 10.0 Gbit/s." })
        load(Locale.US)
        assertTrue(LineText.reasons(r).any { it.second == "The link negotiated 10.0 Gbit/s." })
    }

    @Test
    fun unreadableLinkIsSaidPlainly() {
        load(Locale.US)
        val r = LineFixtures.report(
            link = """{"interface":"eth0","speed_mbps":null,"full_duplex":null,"wifi":false,"usb_limit_mbps":null}""",
            findings = listOf(
                LineFixtures.finding("info", "pass", "link.speed", "The negotiated link speed isn't available for this connection (Wi-Fi or a virtual adapter)."),
                LineFixtures.finding("info", "pass", "link.duplex", "Duplex isn't reported for this connection."),
            ),
        )
        val texts = LineText.reasons(r).map { it.second }
        assertEquals(1, texts.size) // the duplex echo of the same fact is dropped
        assertTrue(texts[0].startsWith("Android doesn't expose this connection's negotiated speed"))
        assertEquals("Link speed unreadable", LineText.linkBadge(r))
    }

    @Test
    fun usbLimitReadsHostLimitedNotCable() {
        load(Locale.US)
        val r = LineFixtures.report(
            overall = "hostLimited", title = "Line clean — host-limited", target = "1g",
            link = """{"interface":"eth0","speed_mbps":1000,"full_duplex":true,"wifi":false,"usb_limit_mbps":480}""",
            down = LineFixtures.tcp(330.0), up = LineFixtures.tcp(310.0),
            findings = listOf(
                LineFixtures.finding("host", "fail", "throughput.down", "download: 330 Mbit/s is the ceiling of this USB connection (about 480 Mbit/s), so this device is the limit, not the cable."),
                LineFixtures.finding("info", "pass", "link.usb", "The adapter is on a USB link limited to about 480 Mbit/s."),
            ),
        )
        assertEquals("Limited by this device's USB port", LineText.title(r))
        val texts = LineText.reasons(r).map { it.second }
        assertTrue(texts.any { it.contains("USB connection is the ceiling, not the cable") })
        assertTrue(texts.any { it == "The adapter is on a USB link limited to about 480 Mbit/s." })
    }

    @Test
    fun plainTextReportHasNoAddresses() {
        load(Locale.US)
        val r = LineFixtures.report()
        val text = LineText.report(r, "Office run", "Dec 9, 2026")
        assertTrue(text.contains("Qualified for 10G"))
        assertTrue(text.contains("Office run"))
        assertTrue(text.contains("Download: 9.4 Gbit/s"))
        assertFalse(text.contains("192.168.1.50"))
        assertFalse(text.contains("eth0"))
    }

    @Test
    fun shareCardHasNoFieldForAnAddress() {
        load(Locale.US)
        val r = LineFixtures.report()
        val card = ShareCard.from(r, "x".repeat(100), "Dec 9, 2026")
        assertEquals(ShareCard.LABEL_MAX, card.label.length)
        val dump = card.toString()
        assertFalse(dump.contains("192.168.1.50"))
        assertFalse(dump.contains("eth0"))
        assertEquals(9400.0, card.downMbps!!, 0.0)
        assertEquals(10000L, card.linkMbps)
    }

    @Test
    fun everyLineStringIsTranslated() {
        val table = JSONObject(File("src/main/assets/strings.json").readText()).getJSONObject("strings")
        for (key in listOf("Line Test", "Why", "New test", "Share card", "Qualified for %@", "Marginal", "Target speed")) {
            val row = table.getJSONArray(key)
            assertEquals(key, 8, row.length())
            for (i in 0 until 8) assertTrue("$key[$i]", row.getString(i).isNotEmpty())
        }
    }
}
