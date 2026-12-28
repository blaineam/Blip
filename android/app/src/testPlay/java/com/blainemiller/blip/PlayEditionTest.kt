package com.blainemiller.blip

import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteractionCollection
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.DiskState
import com.blainemiller.blip.core.GeoStatus
import com.blainemiller.blip.core.SpeedState
import com.blainemiller.blip.core.TraceState
import com.blainemiller.blip.pro.Entitlement
import com.blainemiller.blip.pro.MemoryAllowanceStore
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.ProGateTags
import com.blainemiller.blip.pro.SpeedAllowance
import com.blainemiller.blip.pro.SpeedKind
import com.blainemiller.blip.stats.DeviceSnapshot
import com.blainemiller.blip.ui.BlipTheme
import com.blainemiller.blip.ui.NetworkToolsScreen
import com.blainemiller.blip.ui.SettingsScreen
import com.blainemiller.blip.ui.SpeedScreen
import com.blainemiller.blip.ui.StorageDetail
import org.json.JSONObject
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
import java.io.File
import java.util.Locale

/** Words that would tell someone on Google Play about a paid version. */
private val PAID = Regex("""\bPro\b|licen[cs]e|unlock|upgrade|purchase|\bbuy\b|\bpaid\b|\bfree speed|chip in|sponsor|ko-fi""", RegexOption.IGNORE_CASE)

/** Every text and content description on screen. */
private fun words(roots: SemanticsNodeInteractionCollection): List<String> {
    fun of(node: SemanticsNode): List<String> =
        node.config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text } +
            node.config.getOrNull(SemanticsProperties.ContentDescription).orEmpty() +
            node.children.flatMap(::of)
    return roots.fetchSemanticsNodes().flatMap(::of)
}

/** The Google Play edition's screens: what it doesn't have is not there, and nothing names a paid version. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class PlayEditionTest {
    @get:Rule val compose = createComposeRule()

    private val app: BlipApplication get() = ApplicationProvider.getApplicationContext()
    private val limit = "That's today's 2 speed tests. You can run more tomorrow."

    @Before
    fun aFreshDay() {
        L.load(app, Locale.US)
        Pro.install(Entitlement(emptyList()), allowance = SpeedAllowance(MemoryAllowanceStore(), { false }))
    }

    @After
    fun restore() = Pro.init(app)

    private fun show(content: @Composable () -> Unit) = compose.setContent { BlipTheme { content() } }

    private fun press(text: String) = compose.onNodeWithText(text).performScrollTo().performClick()

    private fun absent(vararg texts: String) {
        for (text in texts) {
            check(compose.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isEmpty()) { "on screen: $text" }
        }
    }

    private fun nothingPaid() {
        val all = words(compose.onAllNodes(isRoot(), useUnmergedTree = true))
        assertTrue("nothing on screen", all.isNotEmpty())
        assertEquals(emptyList<String>(), all.filter { PAID.containsMatchIn(it) })
    }

    @Test
    fun theNetworkTabIsPingOnly() {
        show { NetworkToolsScreen(TraceState(), GeoStatus("absent"), "1.1.1.1", { null }, {}) {} }
        compose.onNodeWithText("Ping").assertExists()
        absent("Traceroute", "traceroute", "Hop locations", "Download")
        nothingPaid()
    }

    @Test
    fun settingsHasNoPaidSectionAndNoHopLocations() {
        show { SettingsScreen(Store(app), GeoStatus("absent"), {}, {}) }
        compose.onNodeWithText("Default ping host").assertExists()
        compose.onNodeWithText("Source code").assertExists()
        absent("Hop locations", "Download", "GitHub Sponsors", "Ko-fi")
        nothingPaid()
    }

    @Test
    fun aDatabaseFromAnEarlierVersionCanStillBeRemoved() {
        var removed = false
        show { SettingsScreen(Store(app), GeoStatus("ready"), {}) { removed = true } }
        press("Remove")
        assertTrue(removed)
        nothingPaid()
    }

    @Test
    fun theThirdSpeedTestOfTheDayGetsOnePlainLine() {
        var started = 0
        show { SpeedScreen(SpeedState(), false, "http://nas:3000", { started++; null }, {}, {}) }
        absent(limit)
        press("Run Test")
        press("Run Test")
        assertEquals(2, started)
        compose.onNodeWithTag(ProGateTags.SPEED_LIMIT).assertExists()
        compose.onNodeWithText(limit).assertExists()
        absent("Run Test")
        nothingPaid()
        // Each kind has its own count: the disk test is untouched.
        assertTrue(Pro.allowance.canStart(SpeedKind.Disk))
    }

    @Test
    fun theDiskTestIsForInternalStorageAndHasTheSameLimit() {
        val runs = mutableListOf<String>()
        val targets = listOf("/data" to "Internal storage", "/sd" to "SD card")
        show { StorageDetail(DeviceSnapshot(), DiskState(), targets, { dir, _, _ -> runs += dir }, {}) }
        absent("SD card")
        press("Run Test")
        press("Run Test")
        assertEquals(listOf("/data", "/data"), runs)
        compose.onNodeWithText(limit).assertExists()
        absent("Run Test")
        nothingPaid()
    }

    @Test
    fun thePaidSheetNeverOpens() {
        Pro.showSheet()
        assertFalse(Pro.sheet.value)
    }

    @Test
    fun thereAreNoLauncherShortcuts() = assertEquals(emptyList<String>(), ShortcutsXml.ids(app))

    @Test
    fun theLimitLineIsTranslatedAndNamesNoPaidVersion() {
        val strings = JSONObject(app.assets.open("strings.json").bufferedReader().use { it.readText() }).getJSONObject("strings")
        for (key in listOf(limit, "This device blocks unprivileged ICMP, so ping can't run here.")) {
            val row = strings.getJSONArray(key).let { a -> List(a.length()) { a.getString(it) } }
            assertEquals(key, 8, row.count { it.isNotBlank() && it != key })
            // "free" in the eight languages, and the paid version's name.
            for (text in row) assertFalse(text, Regex("Pro\\b|kostenlos|grat|無料|무료|免费", RegexOption.IGNORE_CASE).containsMatchIn(text))
        }
    }

    @Test
    fun theShippedCatalogLeavesOutOnlyWhatThisEditionNeverSays() {
        val shipped = JSONObject(app.assets.open("strings.json").bufferedReader().use { it.readText() }).getJSONObject("strings")
        val all = JSONObject(File("src/main/assets/strings.json").readText()).getJSONObject("strings")
        val dropped = all.keys().asSequence().filterNot(shipped::has).toList()
        assertTrue(dropped.contains("Unlock Blip Pro"))
        for (key in shipped.keys()) assertFalse(key, (key + shipped.getJSONArray(key)).contains("Blip Pro"))
        // A dropped string used by the code this edition compiles would show in English, or name the paid version.
        val source = listOf("src/main/java", "src/play/java")
            .flatMap { File(it).walkTopDown().filter { f -> f.extension == "kt" } }
            .joinToString("\n") { it.readText() }
        assertEquals(emptyList<String>(), dropped.filter { source.contains("\"$it\"") })
    }
}
