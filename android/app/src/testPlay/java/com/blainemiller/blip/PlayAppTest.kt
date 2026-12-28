package com.blainemiller.blip

import android.content.Intent
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.BenchState
import com.blainemiller.blip.core.Native
import com.blainemiller.blip.core.SpeedState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.Locale

/** The Google Play edition as a whole: four tabs, no snapshot button, and shortcuts that run nothing. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class PlayAppTest {
    @get:Rule val compose = createEmptyComposeRule()

    private val app: BlipApplication get() = ApplicationProvider.getApplicationContext()

    private fun count(text: String) = compose.onAllNodesWithText(text).fetchSemanticsNodes().size

    @Test
    fun thereIsNoLineTabAndNoSnapshotButton() {
        L.load(app, Locale.US)
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.waitUntil(10_000) { count("Storage") > 0 }
            for (tab in listOf("Overview", "Bench", "Speed")) assertEquals(tab, true, count(tab) > 0)
            assertEquals(0, count("Line"))
            assertEquals(0, count("Pro"))
            assertEquals(0, compose.onAllNodesWithContentDescription("Share snapshot").fetchSemanticsNodes().size)
            compose.onNodeWithContentDescription("Settings").assertExists()
        }
    }

    /** A shortcut pinned from an earlier version still opens the app, and that is all it does. */
    @Test
    fun anOldPinnedShortcutRunsNothing() {
        for (action in listOf(MainActivity.ACTION_SNAPSHOT, MainActivity.ACTION_SPEED, MainActivity.ACTION_BENCH)) {
            val intent = Intent(app, MainActivity::class.java).setAction(action)
            ActivityScenario.launch<MainActivity>(intent).use { scenario ->
                compose.waitForIdle()
                scenario.onActivity { activity -> assertNull(action, shadowOf(activity).nextStartedActivity) }
                assertEquals(action, false, BenchState.parse(Native.benchState()).running)
                assertEquals(action, false, SpeedState.parse(Native.speedState()).running)
                assertEquals(action, 0, count("Unlock Blip Pro"))
            }
        }
    }
}
