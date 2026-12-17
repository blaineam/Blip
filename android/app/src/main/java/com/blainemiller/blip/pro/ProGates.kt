package com.blainemiller.blip.pro

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.blainemiller.blip.ui.t

/** Test tags for the gate surfaces below. */
object ProGateTags {
    const val LOCKED = "proLocked"
    const val SPEED_LIMIT = "proSpeedLimit"
}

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
