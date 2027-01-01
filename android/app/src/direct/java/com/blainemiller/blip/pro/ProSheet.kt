package com.blainemiller.blip.pro

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.blainemiller.blip.ui.Caption
import com.blainemiller.blip.ui.SectionTitle
import com.blainemiller.blip.ui.t
import kotlinx.coroutines.launch

/** Copy that must not drift from docs/PRO.md (a test compares the two). */
object ProCopy {
    /** The optional-support note: shown on every paywall surface, translated into all nine languages. */
    const val SUPPORT_NOTE =
        "Blip Pro is completely optional. Blip is one of more than 24 apps that one person makes as a hobby project, " +
            "not as a full-time job. Your support funds new features and the fixes each new device and " +
            "software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way."

    /** What the free app is, said on the sheet (the docs/PRO.md split). */
    const val FREE_NOTE =
        "Free: the basic monitor, Blip Bench, the widgets, ping and 2 speed tests a day (internet and disk each). " +
            "Everything else is Blip Pro."

    const val SUPPORT_NOTE_TAG = "proSupportNote"
    const val SHEET_TAG = "proSheet"
    const val BUY_TAG = "proBuy"
    const val CLAIM_TAG = "proClaim"
}

/** The small "Pro" label on a locked control. */
@Composable
fun ProBadge(modifier: Modifier = Modifier) {
    Surface(modifier, shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.primaryContainer) {
        Text(
            t("Pro"),
            Modifier.padding(horizontal = 6.dp, vertical = 1.dp),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onPrimaryContainer,
        )
    }
}

/** Hosts the sheet: put once near the app's root. Shows while [Pro.sheet] is true. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProHost() {
    val open by Pro.sheet.collectAsState()
    if (!open) return
    val source by Pro.entitlement.source.collectAsState()
    var message by remember { mutableStateOf<String?>(null) }
    var canClaim by remember { mutableStateOf(Pro.license?.canClaim == true) }
    val scope = rememberCoroutineScope()
    val uri = LocalUriHandler.current
    fun claim(session: String? = null) {
        scope.launch {
            when (val step = Pro.license?.claimPurchase(session)) {
                ClaimStep.Accepted -> { message = t("License key accepted. Thank you!"); Pro.refresh() }
                ClaimStep.Pending -> { canClaim = true; message = t("The payment isn't confirmed yet. Try again in a moment.") }
                is ClaimStep.Failed -> message = t(step.message)
                null -> Unit
            }
        }
    }

    ModalBottomSheet(onDismissRequest = Pro::hideSheet, modifier = Modifier.testTag(ProCopy.SHEET_TAG)) {
        ProSheetContent(
            source = source,
            freeOnly = Pro.license == null,
            message = message,
            onActivate = { key ->
                if (key.trim().startsWith("cs_")) {
                    // A checkout's own id: claimed online. A license key is checked offline.
                    claim(key)
                } else {
                    message = when (Pro.license?.activate(key)) {
                        Activation.Accepted -> t("License key accepted. Thank you!").also { Pro.refresh() }
                        Activation.Expired -> t("That license key has expired.")
                        Activation.Revoked -> t("That license key has been revoked.")
                        null -> null
                        Activation.Invalid -> t("That license key isn't valid for Blip.")
                    }
                }
            },
            canClaim = canClaim,
            onBuy = {
                scope.launch {
                    when (val step = Pro.license?.startPurchase()) {
                        is PurchaseStep.Open -> {
                            canClaim = true
                            message = t("When you've paid, come back and press I've paid.")
                            uri.openUri(step.url)
                        }
                        PurchaseStep.AlreadyPaid -> { message = t("License key accepted. Thank you!"); Pro.refresh() }
                        is PurchaseStep.Failed -> message = t(step.message)
                        null -> Unit
                    }
                }
            },
            onClaim = { claim() },
            onDone = Pro::hideSheet,
        )
    }
}

/** The sheet's body, stateless so it can be shown and tested on its own. */
@Composable
fun ProSheetContent(
    source: Source?,
    freeOnly: Boolean,
    message: String?,
    onActivate: (String) -> Unit,
    onDone: () -> Unit,
    canClaim: Boolean = false,
    onBuy: () -> Unit = {},
    onClaim: () -> Unit = {},
) {
    var key by remember { mutableStateOf("") }
    Column(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(t("Blip Pro"), style = MaterialTheme.typography.headlineSmall)
        if (source != null) {
            Text(t("You have Blip Pro."), style = MaterialTheme.typography.titleMedium)
            Caption(reason(source))
        }

        SectionTitle(t("What Blip Pro adds"))
        for (feature in Feature.gatedOnAndroid) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(label(feature), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                ProBadge()
            }
        }
        Caption(t(ProCopy.FREE_NOTE))

        // Without licensing: no key field, no price, no link to buy.
        if (source == null && !freeOnly) {
            Button(onClick = onBuy, modifier = Modifier.fillMaxWidth().testTag(ProCopy.BUY_TAG)) { Text(t("Buy Blip Pro")) }
            if (canClaim) {
                OutlinedButton(onClick = onClaim, modifier = Modifier.fillMaxWidth().testTag(ProCopy.CLAIM_TAG)) { Text(t("I've paid")) }
            }
            OutlinedTextField(
                value = key,
                onValueChange = { key = it },
                label = { Text(t("License key")) },
                placeholder = { Text(t("Paste your license key")) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Button(onClick = { onActivate(key) }, enabled = key.isNotBlank(), modifier = Modifier.fillMaxWidth()) {
                Text(t("Activate"))
            }
        }
        message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary) }

        Text(
            t(ProCopy.SUPPORT_NOTE),
            Modifier.testTag(ProCopy.SUPPORT_NOTE_TAG).padding(top = 8.dp),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        TextButton(onClick = onDone, modifier = Modifier.align(Alignment.End)) { Text(t("Done")) }
    }
}

private fun reason(source: Source): String = when (source) {
    Source.Store -> t("Unlocked by your purchase.")
    Source.License -> t("Unlocked by your license key.")
    Source.Suite -> t("Unlocked by Miller Suite.")
    Source.None -> ""
}

/** The one-line "what it adds" for each feature this build gates. */
fun label(feature: Feature): String = when (feature) {
    Feature.SpeedTests -> t("More than 2 speed tests a day (internet and disk are counted separately)")
    Feature.CableSpeedTest -> t("The Cable Speed Test and its share card")
    Feature.Traceroute -> t("Traceroute, with city and country for every hop from an offline location database")
    Feature.ExternalDisks -> t("Disk speed tests on SD cards and USB drives")
    Feature.HistoryExport -> t("A full device snapshot file to share or save")
    Feature.Automation -> t("Launcher shortcuts that run a benchmark or a speed test, or share a snapshot")
    // Not on Android (see Feature), so never listed.
    else -> feature.id
}
