package com.blainemiller.blip

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.LineState
import com.blainemiller.blip.line.LineOptions
import com.blainemiller.blip.line.LinkFacts
import com.blainemiller.blip.line.LinkKind
import com.blainemiller.blip.line.LineShare
import com.blainemiller.blip.line.ShareCard
import com.blainemiller.blip.line.ShareCardRenderer
import com.blainemiller.blip.ui.BlipTheme
import com.blainemiller.blip.ui.LineScreen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.Locale

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class LineScreenTest {
    @get:Rule val compose = createComposeRule()

    @Before
    fun english() = L.load(ApplicationProvider.getApplicationContext(), Locale.US)

    private fun see(text: String) {
        check(compose.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isNotEmpty()) { "not on screen: $text" }
    }

    private fun press(text: String) = compose.onNodeWithText(text).performScrollTo().performClick()

    private class Calls {
        var started = 0
        var cancelled = 0
        var server: String? = null
        var options: LineOptions? = null
        var label: String? = null
        var card = 0
        var report = 0
    }

    private fun show(
        state: LineState = LineState(),
        link: LinkFacts? = null,
        error: String? = null,
        server: String = "",
        recent: List<String> = emptyList(),
        options: LineOptions = LineOptions(),
        label: String = "",
        calls: Calls = Calls(),
    ): Calls {
        compose.setContent {
            BlipTheme {
                LineScreen(
                    state, link, error, server, recent, options, label,
                    onServer = { calls.server = it }, onOptions = { calls.options = it }, onLabel = { calls.label = it },
                    start = { calls.started++ }, cancel = { calls.cancelled++ },
                    shareCard = { calls.card++ }, shareReport = { calls.report++ },
                )
            }
        }
        return calls
    }

    @Test
    fun noServerYetAsksForOneAndHasNoStart() {
        show()
        see("iperf3 server")
        compose.onNodeWithText("Start").assertIsNotEnabled()
        compose.onNodeWithText("Use this server").assertIsNotEnabled()
    }

    @Test
    fun enteringAServerAndSavingIt() {
        val calls = show()
        compose.onNodeWithText("iperf3 server (host or host:port)").performTextReplacement("10.0.0.10")
        press("Use this server")
        assertEquals("10.0.0.10", calls.server)
    }

    @Test
    fun oneBigStartOnceAServerIsSet() {
        val calls = show(server = "10.0.0.10", recent = listOf("10.0.0.10", "nas.local"))
        see("10.0.0.10")
        compose.onNodeWithText("Start").assertIsEnabled()
        see("Recent servers")
        press("nas.local")
        assertEquals("nas.local", calls.server)
        press("Start")
        assertEquals(1, calls.started)
    }

    @Test
    fun advancedOptionsSitBehindADisclosure() {
        val calls = show(server = "nas")
        check(compose.onAllNodesWithText("Target speed").fetchSemanticsNodes().isEmpty())
        compose.onNodeWithText("Advanced", substring = true).performClick()
        see("Target speed")
        press("5G")
        assertEquals("5g", calls.options!!.target)
        press("Sustained")
        assertEquals("sustained", calls.options!!.duration)
        press("16")
        assertEquals(16, calls.options!!.streams)
    }

    @Test
    fun wifiIsWarnedAboutBeforeTheRun() {
        show(server = "nas", link = LinkFacts(LinkKind.WIFI, "wlan0"))
        see("You're on Wi-Fi")
    }

    @Test
    fun usbTwoAdapterIsExplainedBeforeTheRun() {
        show(server = "nas", link = LinkFacts(LinkKind.ETHERNET, "eth0", usbLimitMbps = 480))
        see("USB 2.0 link (about 480 Mbit/s)")
        see("host-limited, not a bad cable")
    }

    @Test
    fun unreadableWiredSpeedIsSaidPlainly() {
        show(server = "nas", link = LinkFacts(LinkKind.ETHERNET, "eth0"))
        see("Android doesn't share its negotiated speed")
    }

    @Test
    fun startErrorsAreShown() {
        show(server = "nas", error = "Couldn't reach nas:5201.")
        see("Couldn't reach")
    }

    @Test
    fun runningShowsPhaseGaugesAndCancel() {
        val calls = show(
            state = LineState(running = true, phase = "upload", liveMbps = 812.0, down = listOf(900.0, 940.0), up = listOf(800.0, 812.0)),
            server = "nas", options = LineOptions("1g"),
        )
        see("Upload")
        see("812")
        see("Download")
        press("Cancel")
        assertEquals(1, calls.cancelled)
    }

    @Test
    fun resultShowsVerdictFiguresTilesReasonsAndShares() {
        val r = LineFixtures.report()
        val calls = show(state = LineState(report = r, down = listOf(9400.0, 9400.0), up = listOf(9300.0, 9300.0)), server = "nas", label = "Office")
        see("Qualified for 10G")
        see("9.40")
        see("Latency")
        see("Jitter")
        see("Loss")
        see("Why")
        see("The link negotiated 10.0 Gbit/s.")
        see("10.0 Gbit/s")
        press("Share card")
        press("Share report")
        assertEquals(1, calls.card)
        assertEquals(1, calls.report)
        compose.onNodeWithText("Name this run (optional)").performTextReplacement("Cellar run")
        assertEquals("Cellar run", calls.label)
        press("Run again")
        assertEquals(1, calls.started)
        press("New test")
        compose.waitForIdle()
        compose.onNodeWithText("Start").assertIsEnabled()
    }

    @Test
    fun resultHeaderPerVerdict() {
        show(state = LineState(report = LineFixtures.report(overall = "fail", title = "Not qualified for 10G")))
        see("Not qualified for 10G")
    }

    @Test
    fun shareCardPngIsWrittenWithoutTheAddress() {
        val context = ApplicationProvider.getApplicationContext<android.app.Application>()
        val r = LineFixtures.report()
        val file = LineShare.cardFile(context, r, "Office")
        assertTrue(file.exists() && file.length() > 1000)
        val bmp = android.graphics.BitmapFactory.decodeFile(file.path)
        assertEquals(ShareCardRenderer.WIDTH, bmp.width)
        assertEquals(ShareCardRenderer.HEIGHT, bmp.height)
        // The dark card background, not transparent.
        assertEquals(android.graphics.Color.parseColor("#10131A"), bmp.getPixel(5, 5))
        val card = ShareCard.from(r, "Office", "Dec 9, 2026")
        assertEquals("Office", card.label)
        assertTrue(!card.toString().contains("192.168"))
    }

    @Test
    fun verdictColoursAvoidYellow() {
        val colours = listOf("pass", "hostLimited", "warn", "fail").map { com.blainemiller.blip.line.ShareCardRenderer.verdictColor(it) }
        assertEquals(4, colours.toSet().size)
        for (c in colours) {
            val r = (c shr 16) and 0xFF
            val g = (c shr 8) and 0xFF
            val b = c and 0xFF
            // Yellow and gold have high red and green with low blue.
            assertFalse("yellowish: ${Integer.toHexString(c)}", r > 200 && g > 180 && b < 120)
        }
    }
}
