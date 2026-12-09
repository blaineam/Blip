package com.blainemiller.blip.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.blainemiller.blip.L
import com.blainemiller.blip.core.LineReport
import com.blainemiller.blip.core.LineState
import com.blainemiller.blip.line.LineOptions
import com.blainemiller.blip.line.LineServer
import com.blainemiller.blip.line.LineText
import com.blainemiller.blip.line.LinkFacts
import com.blainemiller.blip.line.LinkKind
import com.blainemiller.blip.line.ShareCardRenderer

/** The iperf3 targets and run lengths the pickers offer. */
val LINE_TARGETS = listOf("1g", "2.5g", "5g", "10g")
val LINE_DURATIONS = listOf("quick", "sustained")
val LINE_STREAMS = listOf(1, 2, 4, 8, 16)

/** Pass green, host-limited blue, marginal purple, fail red. No yellow or gold anywhere. */
fun lineTint(overall: String): Color = when (overall) {
    "pass" -> Tint.Green
    "hostLimited" -> Tint.Blue
    "fail" -> Tint.Red
    else -> Tint.Purple
}

@Composable
fun LineScreen(
    state: LineState,
    link: LinkFacts?,
    startError: String?,
    server: String,
    recent: List<String>,
    options: LineOptions,
    label: String,
    onServer: (String) -> Unit,
    onOptions: (LineOptions) -> Unit,
    onLabel: (String) -> Unit,
    start: () -> Unit,
    cancel: () -> Unit,
    shareCard: (LineReport) -> Unit,
    shareReport: (LineReport) -> Unit,
) = DetailColumn {
    var dismissed by remember(state.report) { mutableStateOf(false) }
    val report = state.report
    when {
        state.running -> LineRunning(state, options.target, cancel)
        report != null && !dismissed -> LineResult(
            report, state, label, onLabel, shareCard, shareReport, again = start, newTest = { dismissed = true },
        )
        else -> LineSetup(
            link, (startError ?: state.error), server, recent, options, onServer, onOptions, start,
        )
    }
}

// --- setup --------------------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LineSetup(
    link: LinkFacts?,
    error: String?,
    server: String,
    recent: List<String>,
    options: LineOptions,
    onServer: (String) -> Unit,
    onOptions: (LineOptions) -> Unit,
    start: () -> Unit,
) {
    var editing by remember { mutableStateOf(server.isBlank()) }
    var draft by remember(server) { mutableStateOf(server) }
    var advanced by remember { mutableStateOf(false) }
    val ready = LineServer.parse(server) != null
    Text(
        t("Qualify an Ethernet run. Run iperf3 -s on a device at the other end of the cable, then enter its address. A router or spare computer works best: a busy NAS can run out of CPU first."),
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    Spacer(Modifier.height(12.dp))
    LinkNotice(link, options.target)
    if (editing || !ready) {
        OutlinedTextField(
            value = draft,
            onValueChange = { draft = it },
            label = { Text(t("iperf3 server (host or host:port)")) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        Button(
            onClick = { onServer(draft.trim()); editing = false },
            enabled = LineServer.parse(draft) != null,
        ) { Text(t("Use this server")) }
    } else {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Caption(t("Server"))
                Text(server, style = MaterialTheme.typography.titleMedium)
            }
            TextButton(onClick = { editing = true; draft = server }) { Text(t("Change")) }
        }
    }
    if (recent.size > 1 || (recent.isNotEmpty() && (editing || !ready))) {
        SectionTitle(t("Recent servers"))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (r in recent) {
                FilterChip(
                    selected = r == server,
                    onClick = { onServer(r); editing = false },
                    label = { Text(r) },
                )
            }
        }
    }
    Spacer(Modifier.height(20.dp))
    // The one big button, once a server is set.
    Button(
        onClick = start,
        enabled = ready && !editing,
        modifier = Modifier.fillMaxWidth().height(64.dp),
        shape = RoundedCornerShape(20.dp),
    ) { Text(t("Start"), fontSize = 22.sp, fontWeight = FontWeight.Bold) }
    error?.let {
        Spacer(Modifier.height(8.dp))
        Text(it, color = Tint.Red, style = MaterialTheme.typography.bodySmall)
    }
    Spacer(Modifier.height(8.dp))
    TextButton(onClick = { advanced = !advanced }) {
        Text((if (advanced) "▾ " else "▸ ") + t("Advanced"))
    }
    if (advanced) {
        Caption(t("Target speed"))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (tg in LINE_TARGETS) {
                FilterChip(options.target == tg, { onOptions(options.copy(target = tg)) }, { Text(LineText.target(tg)) })
            }
        }
        Spacer(Modifier.height(8.dp))
        Caption(t("Duration"))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (d in LINE_DURATIONS) {
                FilterChip(
                    options.duration == d, { onOptions(options.copy(duration = d)) },
                    { Text(if (d == "quick") t("Quick (40 s)") else t("Sustained")) },
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Caption(t("Streams"))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (n in LINE_STREAMS) {
                FilterChip(options.streams == n, { onOptions(options.copy(streams = n)) }, { Text("$n") })
            }
        }
    }
}

/** What Android says about the link the test would use, and the warnings that follow from it. */
@Composable
private fun LinkNotice(link: LinkFacts?, target: String) {
    link ?: return
    val (text, tint) = when {
        link.kind == LinkKind.WIFI -> t("You're on Wi-Fi. A cable run can only be judged over Ethernet: plug in a USB Ethernet adapter first.") to Tint.Purple
        link.kind == LinkKind.NONE -> t("No network connection.") to Tint.Red
        link.kind == LinkKind.ETHERNET && link.usbLimitMbps != null && link.usbLimitMbps < LineText.targetMbps(target) ->
            L.tf("This USB adapter is on a USB 2.0 link (about %@), so it can't carry %@ whatever the cable. A slow result will read host-limited, not a bad cable.", LineText.gbit(link.usbLimitMbps.toDouble()), LineText.target(target)) to Tint.Blue
        link.kind == LinkKind.ETHERNET && link.speedMbps == null ->
            t("Wired link found. Android doesn't share its negotiated speed, so the verdict leans on measured throughput, retransmits and loss.") to Tint.Blue
        link.kind == LinkKind.ETHERNET -> L.tf("Wired link found, negotiated %@.", LineText.gbit((link.speedMbps ?: 0).toDouble())) to Tint.Green
        else -> t("No wired link found. The test will use the connection Android is using.") to Tint.Purple
    }
    Card(
        Modifier.fillMaxWidth().padding(bottom = 12.dp),
        shape = RoundedCornerShape(14.dp),
        colors = CardDefaults.cardColors(containerColor = tint.copy(alpha = 0.14f)),
    ) { Text(text, Modifier.padding(12.dp), style = MaterialTheme.typography.bodyMedium) }
}

// --- running ------------------------------------------------------------------------------------

private fun average(v: List<Double>) = if (v.isEmpty()) null else v.average()

@Composable
private fun LineRunning(state: LineState, target: String, cancel: () -> Unit) {
    val max = LineText.targetMbps(target)
    Text(LineText.phase(state.phase), style = MaterialTheme.typography.titleLarge)
    Spacer(Modifier.height(12.dp))
    val downLive = state.phase == "download"
    val upLive = state.phase == "upload"
    val down = if (downLive) state.liveMbps else average(state.down)
    val up = if (upLive) state.liveMbps else average(state.up)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
        Gauge(down, max, Tint.Green, t("Download"), active = downLive)
        Gauge(up, max, Tint.Blue, t("Upload"), active = upLive)
    }
    Spacer(Modifier.height(16.dp))
    Caption(t("Throughput per second"))
    DualCurve(state.down, Tint.Green, state.up, Tint.Blue, height = 120)
    Spacer(Modifier.height(12.dp))
    OutlinedButton(onClick = cancel) { Text(t("Cancel")) }
}

/** A 240° gauge scaled to the target speed; `null` = not measured yet. */
@Composable
fun Gauge(mbps: Double?, max: Double, tint: Color, caption: String, active: Boolean = false) {
    val (num, unit) = ShareCardRenderer.split(mbps)
    val track = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f)
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(150.dp).semantics { contentDescription = "$caption $num $unit" }, contentAlignment = Alignment.Center) {
            Canvas(Modifier.size(150.dp)) {
                val stroke = 14.dp.toPx()
                val inset = stroke / 2
                val arc = Size(size.width - stroke, size.height - stroke)
                drawArc(track, 150f, 240f, false, Offset(inset, inset), arc, style = Stroke(stroke, cap = StrokeCap.Round))
                val f = ((mbps ?: 0.0) / max).toFloat().coerceIn(0f, 1f)
                if (f > 0f) drawArc(tint, 150f, 240f * f, false, Offset(inset, inset), arc, style = Stroke(stroke, cap = StrokeCap.Round))
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(num, fontSize = 30.sp, fontWeight = FontWeight.Bold, color = if (active || mbps != null) tint else MaterialTheme.colorScheme.onSurfaceVariant)
                if (unit.isNotEmpty()) Caption(unit)
            }
        }
        Caption(caption)
    }
}

// --- result -------------------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LineResult(
    r: LineReport,
    state: LineState,
    label: String,
    onLabel: (String) -> Unit,
    shareCard: (LineReport) -> Unit,
    shareReport: (LineReport) -> Unit,
    again: () -> Unit,
    newTest: () -> Unit,
) {
    val tint = lineTint(r.overall)
    Card(
        Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(containerColor = tint.copy(alpha = 0.16f)),
    ) {
        Column(Modifier.padding(16.dp)) {
            Text(LineText.title(r), fontSize = 26.sp, fontWeight = FontWeight.Bold, color = tint)
            Spacer(Modifier.height(4.dp))
            Text(
                L.tf("Target %@", LineText.target(r.target)) + " · " + LineText.linkBadge(r),
                style = MaterialTheme.typography.bodyMedium,
            )
        }
    }
    Spacer(Modifier.height(16.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
        val max = LineText.targetMbps(r.target)
        Gauge(r.down?.mbps, max, Tint.Green, t("Download"))
        Gauge(r.up?.mbps, max, Tint.Blue, t("Upload"))
    }
    Spacer(Modifier.height(4.dp))
    Caption(L.tf("Target %@, passing from %@", LineText.target(r.target), LineText.gbit(LineText.targetFloor(r.target))))
    Spacer(Modifier.height(12.dp))
    DualCurve(state.down.ifEmpty { r.down?.intervals.orEmpty() }, Tint.Green, state.up.ifEmpty { r.up?.intervals.orEmpty() }, Tint.Blue, height = 80)
    Spacer(Modifier.height(12.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Tile(t("Latency"), LineText.ms(r.latency?.avgMs), Modifier.weight(1f))
        Tile(t("Jitter"), LineText.ms(r.latency?.jitterMs), Modifier.weight(1f))
        Tile(t("Loss"), LineText.lossText(r.worstLossPct), Modifier.weight(1f))
    }
    SectionTitle(t("Why"))
    for ((f, text) in LineText.reasons(r)) {
        Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.Top) {
            // A host/server limit is not the cable's fault: shown as a notice, never a red failure.
            val sev = if (f.severity == "fail" && (f.category == "host" || f.category == "server")) "warn" else f.severity
            Text(
                when (sev) { "fail" -> "✗"; "warn" -> "!"; else -> "✓" },
                color = when (sev) { "fail" -> Tint.Red; "warn" -> Tint.Purple; else -> Tint.Green },
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(end = 8.dp),
            )
            Text(text, style = MaterialTheme.typography.bodyMedium)
        }
    }
    SectionTitle(t("Share"))
    OutlinedTextField(
        value = label,
        onValueChange = { onLabel(it.take(com.blainemiller.blip.line.ShareCard.LABEL_MAX)) },
        label = { Text(t("Name this run (optional)")) },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
    )
    Caption(t("The picture never includes addresses, hostnames or MACs."))
    Spacer(Modifier.height(8.dp))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Button(onClick = { shareCard(r) }) { Text(t("Share card")) }
        OutlinedButton(onClick = { shareReport(r) }) { Text(t("Share report")) }
    }
    Spacer(Modifier.height(16.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Button(onClick = again) { Text(t("Run again")) }
        OutlinedButton(onClick = newTest) { Text(t("New test")) }
    }
}

@Composable
private fun Tile(title: String, value: String, modifier: Modifier = Modifier) {
    Card(
        modifier,
        shape = RoundedCornerShape(14.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
    ) {
        Column(Modifier.padding(12.dp).fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Caption(title)
            Text(value, fontWeight = FontWeight.Bold, fontSize = 16.sp, textAlign = TextAlign.Center)
        }
    }
}
