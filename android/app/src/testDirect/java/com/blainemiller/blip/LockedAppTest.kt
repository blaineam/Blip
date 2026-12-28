package com.blainemiller.blip

import android.content.Intent
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import com.blainemiller.blip.core.BenchState
import com.blainemiller.blip.core.Native
import com.blainemiller.blip.core.SpeedState
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.ProGateTags
import org.junit.After
import org.junit.Assert.assertEquals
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

/** The whole direct build with and without Blip Pro: locked features stay visible and open the Pro sheet. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h2400dp")
class LockedAppTest {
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
    fun theLauncherShortcutsShip() {
        assertEquals(3, ShortcutsXml.ids(app).size)
    }
}
