package com.blainemiller.blip

import android.content.Intent
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.BenchState
import com.blainemiller.blip.core.DiskState
import com.blainemiller.blip.core.GeoStatus
import com.blainemiller.blip.core.Native
import com.blainemiller.blip.core.SpeedState
import com.blainemiller.blip.core.TraceState
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.ProGateTags
import androidx.compose.ui.test.onNodeWithTag
import org.junit.After
import com.blainemiller.blip.speed.PublicSpeedBridge
import com.blainemiller.blip.stats.DeviceStats
import com.blainemiller.blip.stats.SampleRing
import com.blainemiller.blip.stats.SnapshotExport
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.Locale

/** The whole app on the JVM, talking to the real native core. Nothing here uses the network. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class AppTest {
    @get:Rule val compose = createEmptyComposeRule()

    private val app: BlipApplication get() = ApplicationProvider.getApplicationContext()

    private fun waitFor(text: String) = compose.waitUntil(10_000) {
        compose.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isNotEmpty()
    }

    @After
    fun closeTheSheet() = Pro.hideSheet()

    @Test
    fun theCableSpeedTestTabStaysButIsLockedWithoutPro() {
        L.load(app, Locale.US)
        ProTest.lock()
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("Storage")
            compose.onNodeWithText("Line").performClick()
            waitFor("part of Blip Pro")
            compose.onNodeWithTag(ProGateTags.LOCKED).assertExists()
            compose.onNodeWithText("Unlock Blip Pro").performClick()
            compose.waitForIdle()
            assertTrue(Pro.sheet.value)
        }
    }

    @Test
    fun theCableSpeedTestOpensWithPro() {
        L.load(app, Locale.US)
        ProTest.unlock()
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("Storage")
            compose.onNodeWithText("Line").performClick()
            compose.waitForIdle()
            compose.onNodeWithTag(ProGateTags.LOCKED).assertDoesNotExist()
        }
    }

    @Test
    fun launcherShortcutsRunNothingWithoutPro() {
        ProTest.lock()
        for (action in listOf(MainActivity.ACTION_SNAPSHOT, MainActivity.ACTION_SPEED, MainActivity.ACTION_BENCH)) {
            Pro.hideSheet()
            val intent = Intent(app, MainActivity::class.java).setAction(action)
            ActivityScenario.launch<MainActivity>(intent).use { scenario ->
                compose.waitForIdle()
                assertTrue(action, Pro.sheet.value)
                scenario.onActivity { activity -> assertNull(action, shadowOf(activity).nextStartedActivity) }
                assertEquals(action, false, BenchState.parse(Native.benchState()).running)
                assertEquals(action, false, SpeedState.parse(Native.speedState()).running)
            }
        }
    }

    @Test
    fun everyTabAndSettingsOpen() {
        L.load(app, Locale.US)
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("Storage")
            compose.onNodeWithText("Bench").performClick()
            waitFor("Run Benchmark")
            compose.onNodeWithText("Speed").performClick()
            // The Play build opens the public test in the browser instead of running it in the app.
            waitFor(if (BuildConfig.PUBLIC_SPEED_IN_APP) "Run Test" else "Open in browser")
            compose.onAllNodesWithText("Network").onLast().performClick()
            waitFor("Traceroute")
            compose.onNodeWithText("Overview").performClick()
            waitFor("Memory")
            compose.onNodeWithContentDescription("Settings").performClick()
            waitFor("Speed test server")
            compose.onNodeWithContentDescription("Back").performClick()
            waitFor("Memory")
        }
    }

    @Test
    fun detailScreensOpenFromTheirCards() {
        L.load(app, Locale.US)
        ActivityScenario.launch(MainActivity::class.java).use {
            for (card in listOf("CPU", "Memory", "Storage", "Network", "Battery", "Thermal", "Device")) {
                waitFor(card)
                compose.onAllNodesWithText(card).onFirst().performClick()
                compose.waitForIdle()
                compose.onNodeWithContentDescription("Back").performClick()
                compose.waitForIdle()
            }
        }
    }

    @Test
    fun snapshotShortcutOpensTheShareSheet() {
        // Launcher shortcuts and the snapshot file are Pro (automation, historyExport).
        ProTest.unlock()
        val intent = Intent(app, MainActivity::class.java).setAction(MainActivity.ACTION_SNAPSHOT)
        ActivityScenario.launch<MainActivity>(intent).use { scenario ->
            compose.waitForIdle()
            scenario.onActivity { activity ->
                val chooser = shadowOf(activity).nextStartedActivity
                assertEquals(Intent.ACTION_CHOOSER, chooser.action)
            }
        }
    }

    @Test
    fun nativeCoreAnswersAndItsStateParses() {
        app.applyLanguage(Locale.US)
        assertEquals(false, BenchState.parse(Native.benchState()).running)
        assertEquals(false, SpeedState.parse(Native.speedState()).running)
        assertEquals(false, DiskState.parse(Native.diskState()).running)
        assertEquals(false, TraceState.parse(Native.traceState()).running)
        assertNotNull(GeoStatus.parse(Native.geoStatus()).state)
        // A self-hosted address that isn't one is refused before anything is sent.
        assertNotNull(Native.speedStartSelfHosted(""))
    }

    @Test
    fun thePublicSpeedPageFinishesOnlyOnce() {
        app.applyLanguage(Locale.US)
        var finishes = 0
        val bridge = PublicSpeedBridge { finishes++ }
        bridge.postMessage("not json")
        bridge.postMessage("""{"type":"state","live":10,"status":"Upload"}""")
        assertEquals(false, bridge.finished)
        bridge.postMessage("""{"type":"done","down":100,"up":20}""")
        bridge.postMessage("""{"type":"done","down":1,"up":1}""")
        bridge.fail("too late")
        assertEquals(true, bridge.finished)
        assertEquals(1, finishes)
        val failed = PublicSpeedBridge { finishes++ }
        failed.fail("offline")
        assertEquals(2, finishes)
    }

    @Test
    fun applyingTheSameLanguageDoesNothing() {
        app.applyLanguage(Locale.GERMANY)
        assertEquals("Arbeitsspeicher", L.t("Memory"))
        assertEquals(false, app.applyLanguage(Locale.GERMANY))
        assertEquals(true, app.applyLanguage(Locale.US))
    }

    @Test
    fun deviceSamplingFillsTheSnapshot() {
        val stats = DeviceStats(app)
        val s = stats.sample()
        assertTrue(s.coresTotal > 0)
        assertTrue(s.androidVersion.isNotEmpty())
        assertEquals(1, stats.memoryHistory.toList().size)
        val ring = SampleRing(2).apply { add(1.0); add(2.0); add(3.0) }
        assertEquals(listOf(2.0, 3.0), ring.toList())
    }

    @Test
    fun storeRemembersSettingsAndWidgetFacts() {
        val store = Store(app)
        assertNull(store.device())
        assertNull(store.speed())
        assertNull(store.bench())
        store.pingTarget = "   "
        assertEquals("1.1.1.1", store.pingTarget)
        store.writeDevice(100, 40, 1, null)
        store.writeSpeed(250.0, null, "Wi-Fi", 1_700_000_000)
        store.writeBench(1500.0, 1600.0, 1_700_000_000)
        assertNull(store.device()!!.battery)
        assertEquals(40L, store.device()!!.storageFree)
        assertNull(store.speed()!!.up)
        assertEquals(1_700_000_000_000, store.speed()!!.at)
        assertEquals(1600.0, store.bench()!!.best!!, 0.0)
    }

    @Test
    fun snapshotMarkdownHasEverySectionItHasDataFor() {
        val s = DeviceStats(app).sample().copy(
            load = listOf(1.0, 2.0, 3.0), localIPs = listOf("wlan0 10.0.0.2"), dns = listOf("10.0.0.1"),
            gateway = "10.0.0.1", wifiRssi = -60, metered = true, dataSaver = true, vpnActive = true,
        )
        val speed = com.blainemiller.blip.core.SpeedResult(100.0, 20.0, 1_700_000_000, 9.0, null, "nas")
        val text = SnapshotExport.markdown(s, listOf(speed), null)
        for (part in listOf("# Blip Snapshot", "## Device", "## CPU", "## Memory", "## Storage", "## Network",
            "### Local addresses", "## Recent speed tests", "100 Mbps down / 20 up", "metered, data saver", "-60 dBm")) {
            assertTrue(part, text.contains(part))
        }
        assertTrue(!text.contains("## Blip Bench"))
    }
}
