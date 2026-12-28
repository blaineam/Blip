package com.blainemiller.blip.pro

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.blainemiller.blip.ui.t

// The Google Play edition never names a paid version (docs/PRO.md): a feature it doesn't have is
// not on screen, so these stand-ins for the direct build's surfaces (src/direct) draw nothing.
// tools/check-play-purity.sh fails the build if such words reach the bundle some other way.

@Composable
fun ProHost() = Unit

@Suppress("UNUSED_PARAMETER")
@Composable
fun ProBadge(modifier: Modifier = Modifier) = Unit

@Composable
fun LockedCableSpeedTest() = Unit

@Composable
fun LockedTraceroute() = Unit

@Composable
fun ProSettings() = Unit

@Composable
fun SupportBlip() = Unit

/** Shown in place of a speed test's Run button once today's runs are used. */
@Composable
fun SpeedLimitNotice() {
    Text(
        t("That's today's 2 speed tests. You can run more tomorrow."),
        Modifier.fillMaxWidth().testTag(ProGateTags.SPEED_LIMIT),
        style = MaterialTheme.typography.bodyMedium,
    )
}
