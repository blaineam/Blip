package com.blainemiller.blip.pro

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.blainemiller.blip.ui.Caption
import com.blainemiller.blip.ui.SectionTitle
import com.blainemiller.blip.ui.t

// The direct build's Blip Pro and donation surfaces. src/play has the same functions for the
// Google Play edition, where nothing on screen may name a paid version: keep the two in step.

/**
 * What a locked whole-screen feature shows (the Cable Speed Test tab, the Traceroute mode): its
 * name with the [ProBadge], one plain sentence, and a button that opens the Pro sheet.
 */
@Composable
fun ProLocked(title: String, detail: String, onUnlock: () -> Unit = Pro::showSheet) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp).testTag(ProGateTags.LOCKED), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            ProBadge()
        }
        Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Button(onClick = onUnlock) { Text(t("Unlock Blip Pro")) }
    }
}

/** Shown in place of a speed test's Run button once today's free runs are spent. */
@Composable
fun SpeedLimitNotice(onUnlock: () -> Unit = Pro::showSheet) {
    Column(Modifier.fillMaxWidth().testTag(ProGateTags.SPEED_LIMIT), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            t("You have used today's 2 free speed tests. Blip Pro removes the limit."),
            style = MaterialTheme.typography.bodyMedium,
        )
        Button(onClick = onUnlock) { Text(t("Unlock Blip Pro")) }
    }
}

/** The Line tab without Pro. */
@Composable
fun LockedCableSpeedTest() = ProLocked(
    t("Cable Speed Test"),
    t("Qualify a wired link against any iperf3 server and share the result card. The Cable Speed Test is part of Blip Pro."),
)

/** The Traceroute mode without Pro. */
@Composable
fun LockedTraceroute() = ProLocked(
    t("Traceroute"),
    t("Live traceroute with loss and latency for every hop, and a city and country for each one. Traceroute is part of Blip Pro; ping stays free."),
)

/** The Blip Pro section at the top of Settings. */
@Composable
fun ProSettings() {
    SectionTitle(t("Blip Pro"))
    TextButton(onClick = Pro::showSheet, modifier = Modifier.padding(0.dp)) { Text(t("What Blip Pro adds")) }
}

/** The donation links in Settings › About. */
@Composable
fun SupportBlip() {
    val context = LocalContext.current
    Caption(t("Blip is free and open source. If it's useful to you, you can chip in."))
    for ((label, link) in listOf(
        "GitHub Sponsors" to "https://github.com/sponsors/blaineam",
        "Ko-fi" to "https://ko-fi.com/blaineam",
    )) {
        TextButton(onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))) }, modifier = Modifier.padding(0.dp)) {
            Text(label)
        }
    }
}
