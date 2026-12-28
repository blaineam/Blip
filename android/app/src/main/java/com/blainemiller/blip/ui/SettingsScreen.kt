package com.blainemiller.blip.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.blainemiller.blip.BuildConfig
import com.blainemiller.blip.Store
import com.blainemiller.blip.core.GeoStatus
import com.blainemiller.blip.pro.Feature
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.ProBadge
import com.blainemiller.blip.pro.ProSettings
import com.blainemiller.blip.pro.SupportBlip
import com.blainemiller.blip.pro.allowsPro
import com.blainemiller.blip.pro.offersPro

@Composable
fun SettingsScreen(store: Store, geo: GeoStatus, downloadGeo: () -> Unit, removeGeo: () -> Unit) = DetailColumn {
    val context = LocalContext.current
    var isPublic by remember { mutableStateOf(store.speedServerPublic) }
    var url by remember { mutableStateOf(store.selfHostedUrl) }
    var pingTarget by remember { mutableStateOf(store.pingTarget) }

    val geoAllowed = allowsPro(Feature.Traceroute)

    ProSettings()

    SectionTitle(t("Speed test server"))
    // The whole row picks the server, label included.
    Row(
        Modifier.fillMaxWidth().selectable(selected = isPublic, role = Role.RadioButton) { isPublic = true; store.speedServerPublic = true },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RadioButton(selected = isPublic, onClick = null, modifier = Modifier.padding(12.dp))
        Text(t("OpenSpeedTest (public)"))
    }
    // The whole row picks the server, label included.
    Row(
        Modifier.fillMaxWidth().selectable(selected = !isPublic, role = Role.RadioButton) { isPublic = false; store.speedServerPublic = false },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RadioButton(selected = !isPublic, onClick = null, modifier = Modifier.padding(12.dp))
        Text(t("Self-hosted"))
    }
    if (!isPublic) {
        OutlinedTextField(
            value = url,
            onValueChange = { url = it; store.selfHostedUrl = it },
            label = { Text(t("Server address")) },
            placeholder = { Text("http://192.168.1.10:3000") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Caption(t("An OpenSpeedTest server on your network or VPS, e.g. the openspeedtest Docker image."))
    }

    SectionTitle(t("Network tools"))
    OutlinedTextField(
        value = pingTarget,
        onValueChange = { pingTarget = it; store.pingTarget = it },
        label = { Text(t("Default ping host")) },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
    )
    // Hop locations belong to traceroute. Where it isn't offered (Google Play), the row is there only
    // to remove a database an earlier version downloaded.
    if (offersPro(Feature.Traceroute) || geo.state == "ready") {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                when (geo.state) {
                    "ready" -> t("Hop locations: installed")
                    "downloading" -> t("Downloading…")
                    else -> t("Hop locations: not installed")
                },
                Modifier.weight(1f),
            )
            if (geo.state == "ready") {
                TextButton(onClick = removeGeo) { Text(t("Remove")) }
            } else if (geo.state != "downloading") {
                // The offline location database is Pro (traceroute); one already installed stays.
                TextButton(onClick = { if (geoAllowed) downloadGeo() else Pro.showSheet() }) {
                    Text(t("Download"))
                    if (!geoAllowed) ProBadge(Modifier.padding(start = 6.dp))
                }
            }
        }
    }

    SectionTitle(t("About"))
    Text("Blip ${BuildConfig.VERSION_NAME}", style = MaterialTheme.typography.bodyMedium)
    SupportBlip()
    for ((label, link) in listOf(
        t("Source code") to "https://github.com/blaineam/blip",
        t("Report an issue") to "https://github.com/blaineam/blip/issues",
    )) {
        TextButton(onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))) }, modifier = Modifier.padding(0.dp)) {
            Text(label)
        }
    }
    Caption(t("Blip runs as you — no special permissions, no tracking, nothing leaves the device unless you run a network test."))
}
