package com.blainemiller.blip

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.DiskState
import com.blainemiller.blip.core.GeoStatus
import com.blainemiller.blip.core.SpeedState
import com.blainemiller.blip.core.TraceState
import com.blainemiller.blip.stats.DeviceSnapshot
import com.blainemiller.blip.ui.NetworkToolsScreen
import com.blainemiller.blip.ui.SpeedScreen
import com.blainemiller.blip.ui.StorageDetail
import com.blainemiller.blip.pro.Feature
import com.blainemiller.blip.pro.MemoryAllowanceStore
import com.blainemiller.blip.pro.ProGateTags
import com.blainemiller.blip.pro.SpeedAllowance
import com.blainemiller.blip.pro.SpeedKind
import com.blainemiller.blip.pro.label
import com.blainemiller.blip.pro.Entitlement
import com.blainemiller.blip.pro.EntitlementProvider
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.ProCopy
import com.blainemiller.blip.pro.ProSheetContent
import com.blainemiller.blip.pro.Source
import com.blainemiller.blip.ui.BlipTheme
import com.blainemiller.blip.ui.SettingsScreen
import org.junit.After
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

/** The Pro sheet's body, and the gate on a locked control, rendered on the JVM. Direct build only. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class ProSheetTest {
    @get:Rule val compose = createComposeRule()

    @Before
    fun english() = L.load(ApplicationProvider.getApplicationContext(), Locale.US)

    @After
    fun restoreRealEntitlement() {
        Pro.hideSheet()
        Pro.init(ApplicationProvider.getApplicationContext())
    }

    private fun show(content: @Composable () -> Unit) = compose.setContent { BlipTheme { content() } }

    private fun see(text: String) {
        check(compose.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isNotEmpty()) { "not on screen: $text" }
    }

    private fun sheet(source: Source? = null, freeOnly: Boolean = false, message: String? = null, onActivate: (String) -> Unit = {}) =
        show { ProSheetContent(source, freeOnly, message, onActivate = onActivate, onDone = {}) }

    @Test
    fun theSheetAlwaysCarriesTheSupportNote() {
        sheet()
        compose.onNodeWithTag(ProCopy.SUPPORT_NOTE_TAG).assertExists()
        see("completely optional")
        see("What Blip Pro adds")
        see("snapshot file")
        see("Free: the basic monitor")
        see("Everything else is Blip Pro")
        // Nothing in the free-only copy promises what is now Pro.
        check(compose.onAllNodesWithText("Free, always").fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun theSheetListsOnlyWhatAndroidHasAndGates() {
        sheet()
        for (feature in Feature.gatedOnAndroid) see(label(feature))
        see("More than 2 speed tests a day")
        see("The Cable Speed Test and its share card")
        see("Traceroute, with city and country")
        see("SD cards and USB drives")
        see("Launcher shortcuts")
        // Scheduled tests, Keep Awake, drive health, colours and process control are not in the app.
        for (absent in listOf("Scheduled", "Keep Awake", "Drive health", "colors", "Ending processes")) {
            check(compose.onAllNodesWithText(absent, substring = true, ignoreCase = true).fetchSemanticsNodes().isEmpty()) { "listed: $absent" }
        }
        // No grandfathering copy any more.
        check(compose.onAllNodesWithText("before it had paid features", substring = true).fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun withoutLicensingThereIsNothingToBuy() {
        sheet(freeOnly = true)
        see("What Blip Pro adds")
        for (absent in listOf("License key", "Activate", "Buy for", "Restore purchase", "Price loading")) {
            check(compose.onAllNodesWithText(absent, substring = true).fetchSemanticsNodes().isEmpty()) { "offered without licensing: $absent" }
        }
        compose.onNodeWithTag(ProCopy.SUPPORT_NOTE_TAG).assertExists()
    }

    @Test
    fun sideloadBuildTakesALicenseKey() {
        var entered = ""
        sheet(onActivate = { entered = it })
        see("License key")
        compose.onNodeWithText("Activate").assertIsNotEnabled()
        compose.onNodeWithText("License key").performScrollTo().performTextReplacement("BLP1.a.b")
        compose.onNodeWithText("Activate").performScrollTo().assertIsEnabled().performClick()
        assertEquals("BLP1.a.b", entered)
    }

    @Test
    fun anEntitledUserSeesWhyAndNoKeyField() {
        sheet(source = Source.Store)
        see("You have Blip Pro.")
        see("Unlocked by your purchase.")
        check(compose.onAllNodesWithText("License key").fetchSemanticsNodes().isEmpty())
        compose.onNodeWithTag(ProCopy.SUPPORT_NOTE_TAG).assertExists()
    }

    private class Fixed(private val answer: Source?) : EntitlementProvider {
        override suspend fun grant() = answer
        override fun cachedGrant() = answer
    }

    @Test
    fun aLockedDownloadOpensTheSheetAndAnEntitledOneRuns() {
        var downloads = 0
        val store = Store(ApplicationProvider.getApplicationContext())

        Pro.install(Entitlement(listOf(Fixed(null))))
        show { SettingsScreen(store, GeoStatus("absent"), { downloads++ }, {}) }
        check(compose.onAllNodesWithText("Pro").fetchSemanticsNodes().isNotEmpty()) { "no Pro badge" }
        compose.onNodeWithText("Download").performScrollTo().performClick()
        assertEquals(0, downloads)
        assertTrue(Pro.sheet.value)
    }

    @Test
    fun anEntitledDownloadRunsAndShowsNoBadge() {
        var downloads = 0
        val store = Store(ApplicationProvider.getApplicationContext())
        Pro.install(Entitlement(listOf(Fixed(Source.Suite))))
        show { SettingsScreen(store, GeoStatus("absent"), { downloads++ }, {}) }
        compose.onNodeWithText("Download").performScrollTo().performClick()
        assertEquals(1, downloads)
        assertFalse(Pro.sheet.value)
        check(compose.onAllNodesWithText("Pro").fetchSemanticsNodes().isEmpty()) { "badge on an unlocked control" }
    }

    // --- locked and spent behaviours ------------------------------------------------------------

    private fun lockedWith(allowance: SpeedAllowance = SpeedAllowance(MemoryAllowanceStore(), { false })) {
        Pro.install(Entitlement(listOf(Fixed(null))), allowance = allowance)
    }

    private fun press(text: String) = compose.onNodeWithText(text).performScrollTo().performClick()

    @Test
    fun lockedTracerouteShowsTheBadgeAndOpensTheSheetWhilePingStaysFree() {
        lockedWith()
        var traced = 0
        show { NetworkToolsScreen(TraceState(), GeoStatus("absent"), "1.1.1.1", { traced++; null }, {}) {} }
        // Ping is the first mode and needs nothing.
        see("Ping")
        press("Traceroute")
        see("part of Blip Pro")
        compose.onNodeWithTag(ProGateTags.LOCKED).assertExists()
        check(compose.onAllNodesWithText("Download").fetchSemanticsNodes().isEmpty()) { "hop-location download offered while locked" }
        press("Unlock Blip Pro")
        assertTrue(Pro.sheet.value)
        assertEquals(0, traced)
    }

    @Test
    fun unlockedTracerouteStartsAndOffersTheDatabase() {
        Pro.install(Entitlement(listOf(Fixed(Source.Suite))))
        var traced = ""
        show { NetworkToolsScreen(TraceState(), GeoStatus("absent"), "1.1.1.1", { traced = it; null }, {}) {} }
        press("Traceroute")
        compose.onNodeWithTag(ProGateTags.LOCKED).assertDoesNotExist()
        press("Trace")
        assertEquals("1.1.1.1", traced)
        see("Download")
    }

    @Test
    fun theInternetSpeedTestAllowsTwoFreeRunsThenOffersUnlock() {
        lockedWith()
        var started = 0
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { started++; null }, {}, {}, publicInApp = false) }
        press("Run Test")
        assertEquals(1, started)
        press("Run Test")
        assertEquals(2, started)
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertExists()
        see("You have used today's 2 free speed tests")
        check(compose.onAllNodesWithText("Run Test").fetchSemanticsNodes().isEmpty()) { "Run Test offered after the limit" }
        press("Unlock Blip Pro")
        assertTrue(Pro.sheet.value)
        assertEquals(2, Pro.allowance.used(SpeedKind.Internet))
        assertEquals(0, Pro.allowance.used(SpeedKind.Disk))
    }

    @Test
    fun aRunThatDidNotStartDoesNotUseUpAFreeRun() {
        lockedWith()
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { "bad address" }, {}, {}, publicInApp = false) }
        press("Run Test")
        press("Run Test")
        press("Run Test")
        assertEquals(0, Pro.allowance.used(SpeedKind.Internet))
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertDoesNotExist()
    }

    @Test
    fun anAlreadySpentDayShowsTheNoticeImmediately() {
        val allowance = SpeedAllowance(MemoryAllowanceStore(), { false })
        allowance.consume(SpeedKind.Internet)
        allowance.consume(SpeedKind.Internet)
        lockedWith(allowance)
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { null }, {}, {}, publicInApp = false) }
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertExists()
    }

    @Test
    fun proSpeedTestsAreUnlimited() {
        Pro.install(Entitlement(listOf(Fixed(Source.Store))), allowance = SpeedAllowance(MemoryAllowanceStore(), { true }))
        var started = 0
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { started++; null }, {}, {}, publicInApp = false) }
        repeat(5) { press("Run Test") }
        assertEquals(5, started)
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertDoesNotExist()
    }

    private val targets = listOf("/data" to "Internal storage", "/sd" to "SD card")

    @Test
    fun externalDisksAreProAndTheInternalDiskStaysFree() {
        lockedWith()
        var dir = ""
        show { StorageDetail(DeviceSnapshot(), DiskState(), targets, { d, _, _ -> dir = d }, {}) }
        // The SD card chip carries the badge and opens the sheet; it does not become the target.
        press("SD card")
        assertTrue(Pro.sheet.value)
        press("Run Test")
        assertEquals("/data", dir)
    }

    @Test
    fun anUnlockedUserCanTestAnExternalDisk() {
        Pro.install(Entitlement(listOf(Fixed(Source.Suite))), allowance = SpeedAllowance(MemoryAllowanceStore(), { true }))
        var dir = ""
        show { StorageDetail(DeviceSnapshot(), DiskState(), targets, { d, _, _ -> dir = d }, {}) }
        press("SD card")
        assertFalse(Pro.sheet.value)
        press("Run Test")
        assertEquals("/sd", dir)
    }

    @Test
    fun theDiskSpeedTestHasItsOwnTwoFreeRuns() {
        lockedWith()
        var runs = 0
        show { StorageDetail(DeviceSnapshot(), DiskState(), targets.take(1), { _, _, _ -> runs++ }, {}) }
        press("Run Test")
        press("Run Test")
        assertEquals(2, runs)
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertExists()
        assertEquals(2, Pro.allowance.used(SpeedKind.Disk))
        assertEquals(0, Pro.allowance.used(SpeedKind.Internet))
    }
}
