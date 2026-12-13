package com.blainemiller.blip

import android.content.Intent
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
import com.blainemiller.blip.core.BenchResult
import com.blainemiller.blip.core.BenchState
import com.blainemiller.blip.core.Category
import com.blainemiller.blip.core.DiskResult
import com.blainemiller.blip.core.DiskState
import com.blainemiller.blip.core.GeoStatus
import com.blainemiller.blip.core.Geo
import com.blainemiller.blip.core.Hop
import com.blainemiller.blip.core.Leg
import com.blainemiller.blip.core.SpeedResult
import com.blainemiller.blip.core.SpeedState
import com.blainemiller.blip.core.TraceState
import com.blainemiller.blip.stats.Cluster
import com.blainemiller.blip.stats.DeviceSnapshot
import com.blainemiller.blip.ui.BatteryDetail
import com.blainemiller.blip.ui.BenchScreen
import com.blainemiller.blip.ui.BlipTheme
import com.blainemiller.blip.ui.CpuDetail
import com.blainemiller.blip.ui.DeviceDetail
import com.blainemiller.blip.ui.MemoryDetail
import com.blainemiller.blip.ui.NetworkDetail
import com.blainemiller.blip.ui.NetworkToolsScreen
import com.blainemiller.blip.ui.OverviewScreen
import com.blainemiller.blip.ui.SettingsScreen
import com.blainemiller.blip.ui.SpeedScreen
import com.blainemiller.blip.ui.StorageDetail
import com.blainemiller.blip.ui.ThermalDetail
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.Locale

/** Every screen, rendered with the states that change what it shows. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
// Tall enough that nothing on a screen is left uncomposed.
@Config(qualifiers = "w412dp-h2400dp")
class ScreensTest {
    @get:Rule val compose = createComposeRule()

    @Before
    fun english() {
        L.load(ApplicationProvider.getApplicationContext(), Locale.US)
        // These tests exercise the screens' behaviour with Blip Pro held; the locked and
        // spent states are in ProSheetTest.
        ProTest.unlock()
    }

    private fun show(content: @Composable () -> Unit) = compose.setContent { BlipTheme { content() } }

    private fun see(text: String) {
        check(compose.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isNotEmpty()) { "not on screen: $text" }
    }

    private fun press(text: String) = compose.onNodeWithText(text).performScrollTo().performClick()

    private val phone = DeviceSnapshot(
        coresTotal = 8, coresPerformance = 4, coresEfficiency = 4,
        clusters = listOf(Cluster(4, 1200, 1800), Cluster(4, null, 2850)),
        clockPercent = 55.0, load = listOf(1.0, 0.5, 0.25), soc = "Google Tensor", abi = "arm64-v8a",
        memoryTotal = 12L shl 30, memoryAvailable = 6L shl 30, memoryThreshold = 300L shl 20,
        memoryCached = 2L shl 30, swapTotal = 4L shl 30, swapFree = 3L shl 30, appFootprint = 90L shl 20,
        storageTotal = 128_000_000_000, storageFree = 4_000_000_000,
        batteryLevel = 0.85, batteryState = "Charging", plugged = "USB", batteryHealth = "Good",
        batteryTempC = 31.5, batteryVoltageMv = 4200, batteryCurrentMa = 900, batteryChargeMah = 4100,
        batteryCycles = 120, batteryTechnology = "Li-ion", powerSave = true,
        thermalState = 2, thermalStatusRaw = 3, thermalHeadroom = 0.9,
        interfaceType = "Wi-Fi", interfaceName = "wlan0", metered = true, dataSaver = true, vpnActive = true,
        localIPs = listOf("wlan0 192.168.1.20"), dns = listOf("192.168.1.1"), gateway = "192.168.1.1",
        privateDns = "Automatic", downKbps = 90_000, upKbps = 20_000,
        wifiRssi = -55, wifiLinkMbps = 866, wifiFrequencyMhz = 5200,
        manufacturer = "Google", model = "Pixel 9", marketingName = "Pixel 9", androidVersion = "16", sdk = 36,
        securityPatch = "2026-11-05", uptimeMs = 90_000_000, awakeMs = 40_000_000, bootMillis = 1_700_000_000_000,
    )

    private val result = BenchResult(
        1_700_000_000, "quick", 1500.0, Category("Single", 1100.0), Category("Multi", 4200.0),
        Category("Memory", 900.0), Category("GPU", 2000.0), 0.8, "Pixel 9",
    )

    @Test
    fun overviewShowsEveryCardAndOpensOne() {
        var opened = ""
        show { OverviewScreen(phone, listOf(10.0, 20.0, 30.0), listOf(40.0, 50.0), listOf(0.0, 1.0, 2.0)) { opened = it } }
        for (label in listOf("CPU", "Memory", "Storage", "Network", "Battery", "Thermal", "Pixel 9")) see(label)
        see("Storage is nearly full")
        see("metered · Data Saver · VPN")
        compose.onNodeWithText("CPU").performClick()
        assertEquals("cpu", opened)
    }

    @Test
    fun overviewOfAQuietOfflineDevice() {
        show { OverviewScreen(DeviceSnapshot(coresTotal = 4, interfaceType = "Offline"), emptyList(), emptyList(), emptyList()) {} }
        see("Offline")
        see("Current route")
        see("—")
    }

    @Test
    fun cpuDetail() {
        show { CpuDetail(phone, listOf(10.0, 90.0)) }
        see("2.85 GHz")
    }

    @Test
    fun memoryDetail() {
        show { MemoryDetail(phone, listOf(10.0, 90.0)) }
        see("12.0 GB")
    }

    @Test
    fun batteryDetail() {
        show { BatteryDetail(phone) }
        see("85%")
        see("Li-ion")
    }

    @Test
    fun thermalDetail() {
        show { ThermalDetail(phone, listOf(0.0, 2.0, 1.0)) }
        see("Serious")
    }

    @Test
    fun deviceDetail() {
        show { DeviceDetail(phone, "Mali-G715") }
        see("Mali-G715")
        see("2026-11-05")
    }

    @Test
    fun networkDetailRevealsThePublicAddressOnlyOnRequest() {
        var asked = 0
        show { NetworkDetail(phone, null, false) { asked++ } }
        see("192.168.1.20")
        see("-55 dBm")
        assertEquals(0, asked)
        press("Show public IP")
        assertEquals(1, asked)
    }

    @Test
    fun storageDetailStartsADiskTestAndShowsResults() {
        var started: Pair<String, Int>? = null
        val done = DiskResult(900.0, 1800.0, 25_000.0, 1_700_000_000, "Internal storage", 256)
        show {
            StorageDetail(phone, DiskState(last = done, history = listOf(done, done), error = "disk said no"),
                listOf("/data" to "Internal storage"), { dir, mb, _ -> started = dir to mb }, {})
        }
        see("disk said no")
        see("Random 4K read")
        press("256 MB")
        press("Run Test")
        assertEquals("/data" to 256, started)
    }

    @Test
    fun storageDetailWhileRunningCanCancel() {
        var cancelled = false
        show { StorageDetail(phone, DiskState(running = true, phase = "write", progress = 0.5), listOf("/data" to "Internal storage"), { _, _, _ -> }) { cancelled = true } }
        press("Cancel")
        assertEquals(true, cancelled)
    }

    @Test
    fun benchIdleStartsBothProfiles() {
        val runs = mutableListOf<Boolean>()
        show { BenchScreen(BenchState(), { runs.add(it) }, {}) }
        press("Run Benchmark")
        press("Quick")
        assertEquals(listOf(false, true), runs)
    }

    @Test
    fun benchRunningShowsLegs() {
        var cancelled = false
        show {
            BenchScreen(BenchState(running = true, phaseLabel = "Memory", progress = 0.4,
                legs = listOf(Leg("single", "Single leg", 1000.0), Leg("sustained", "Sustained leg", 92.0))), {}) { cancelled = true }
        }
        see("Single leg")
        see("92%")
        press("Cancel")
        assertEquals(true, cancelled)
    }

    @Test
    fun benchResultAndHistory() {
        show { BenchScreen(BenchState(last = result, history = listOf(result, result), best = 1500.0), {}, {}) }
        see("Personal best")
        see("20% slower under load")
        see("History")
        press("Share")
    }

    @Test
    fun speedNeedsAServerAddressWhenSelfHosted() {
        var settings = false
        show { SpeedScreen(SpeedState(), false, "", { null }, {}, { settings = true }) }
        compose.onNodeWithText("Run Test").assertIsNotEnabled()
        press("Server")
        assertEquals(true, settings)
    }

    @Test
    fun storeBuildSendsThePublicTestToTheBrowser() {
        var startedInApp = false
        show { SpeedScreen(SpeedState(), true, "", { startedInApp = true; null }, {}, {}, publicInApp = false) }
        see("in your browser")
        press("Open in browser")
        compose.waitForIdle()
        val opened = shadowOf(ApplicationProvider.getApplicationContext<android.app.Application>()).nextStartedActivity
        assertEquals(Intent.ACTION_VIEW, opened.action)
        assertEquals("openspeedtest.com", opened.data!!.host)
        assertEquals(false, startedInApp)
    }

    @Test
    fun storeBuildStillRunsASelfHostedTestInTheApp() {
        var started = false
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { started = true; null }, {}, {}, publicInApp = false) }
        press("Run Test")
        assertEquals(true, started)
    }

    @Test
    fun speedShowsAStartError() {
        show { SpeedScreen(SpeedState(), true, "", { "bad address" }, {}, {}, publicInApp = true) }
        compose.onNodeWithText("Run Test").assertIsEnabled()
        press("Run Test")
        see("bad address")
    }

    @Test
    fun speedRunning() {
        var cancelled = false
        show { SpeedScreen(SpeedState(running = true, phase = "upload", liveMbps = 42.0, down = listOf(1.0, 2.0), up = listOf(1.0, 3.0)), true, "", { null }, { cancelled = true }, {}) }
        see("42.0 Mbps")
        press("Cancel")
        assertEquals(true, cancelled)
    }

    @Test
    fun speedResultAndHistory() {
        val r = SpeedResult(250.0, 40.0, 1_700_000_000, 12.0, 80.0, "public")
        show { SpeedScreen(SpeedState(last = r, history = listOf(r, r.copy(upMbps = null)), down = listOf(1.0, 2.0)), true, "", { null }, {}, {}) }
        see("250 Mbps")
        see("Latency under load")
        see("OpenSpeedTest")
    }

    @Test
    fun settingsSaveWhatIsTyped() {
        val store = Store(ApplicationProvider.getApplicationContext())
        var downloads = 0
        show { SettingsScreen(store, GeoStatus("absent"), { downloads++ }, {}) }
        press("Self-hosted")
        compose.onNodeWithText("Server address").performScrollTo().performTextReplacement(" http://nas:3000 ")
        compose.onNodeWithText("Default ping host").performScrollTo().performTextReplacement("9.9.9.9")
        press("Download")
        assertEquals(false, store.speedServerPublic)
        assertEquals("http://nas:3000", store.selfHostedUrl)
        assertEquals("9.9.9.9", store.pingTarget)
        assertEquals(1, downloads)
        press("OpenSpeedTest (public)")
        assertEquals(true, store.speedServerPublic)
        press("Source code")
    }

    @Test
    fun settingsOffersRemovalOnceInstalled() {
        var removed = false
        show { SettingsScreen(Store(ApplicationProvider.getApplicationContext()), GeoStatus("ready"), {}) { removed = true } }
        see("Hop locations: installed")
        press("Remove")
        assertEquals(true, removed)
    }

    @Test
    fun tracerouteListsHops() {
        var traced = ""
        var downloads = 0
        val trace = TraceState(host = "1.1.1.1", passes = 3, hops = listOf(
            Hop(1, "10.0.0.1", 3, 3, 0.0, 1.0, 1.1, 0.9, 1.4, null),
            Hop(2, "", 3, 0, 100.0, null, null, null, null, Geo(1.0, 2.0, "Denver", "United States")),
        ))
        show { NetworkToolsScreen(trace, GeoStatus("absent"), "1.1.1.1", { traced = it; "no route" }, {}) { downloads++ } }
        press("Traceroute")
        see("10.0.0.1")
        see("Denver, United States")
        press("Trace")
        see("no route")
        press("Download")
        assertEquals("1.1.1.1", traced)
        assertEquals(1, downloads)
    }
}
