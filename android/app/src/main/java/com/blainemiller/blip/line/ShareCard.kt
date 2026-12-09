package com.blainemiller.blip.line

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import com.blainemiller.blip.L
import com.blainemiller.blip.core.LineReport
import java.util.Locale

/**
 * The picture a person posts. It is built from [ShareCard], which has no field for an address,
 * hostname, interface name or MAC, so none can reach the picture; the only free text is the label
 * the person typed themselves.
 */
data class ShareCard(
    val overall: String,
    val title: String,
    val target: String,
    val downMbps: Double?,
    val upMbps: Double?,
    /** Negotiated speed in Mbit/s; null = Android didn't say. */
    val linkMbps: Long?,
    val fullDuplex: Boolean?,
    val wifi: Boolean,
    val latencyMs: Double?,
    val jitterMs: Double?,
    val lossPct: Double?,
    val graphDown: List<Double>,
    val graphUp: List<Double>,
    val date: String,
    val label: String,
) {
    companion object {
        const val LABEL_MAX = 40

        fun from(r: LineReport, label: String, date: String) = ShareCard(
            overall = r.overall,
            title = LineText.title(r),
            target = r.target,
            downMbps = r.down?.mbps,
            upMbps = r.up?.mbps,
            linkMbps = r.link?.speedMbps,
            fullDuplex = r.link?.fullDuplex,
            wifi = r.link?.wifi == true,
            latencyMs = r.latency?.avgMs,
            jitterMs = r.latency?.jitterMs,
            lossPct = r.worstLossPct,
            graphDown = r.down?.intervals.orEmpty(),
            graphUp = r.up?.intervals.orEmpty(),
            date = date,
            label = label.trim().take(LABEL_MAX),
        )
    }
}

object ShareCardRenderer {
    const val WIDTH = 1080
    const val HEIGHT = 1350

    private val BG = Color.parseColor("#10131A")
    private val PANEL = Color.parseColor("#1A1F2A")
    private val TEXT = Color.parseColor("#F2F4F8")
    private val MUTED = Color.parseColor("#9AA3B2")
    private val GREEN = Color.parseColor("#30D158")
    private val BLUE = Color.parseColor("#0A84FF")
    private val PURPLE = Color.parseColor("#BF5AF2")
    private val RED = Color.parseColor("#FF453A")

    /** Pass green, host-limited blue, marginal purple, fail red. No yellow or gold anywhere. */
    fun verdictColor(overall: String) = when (overall) {
        "pass" -> GREEN
        "hostLimited" -> BLUE
        "fail" -> RED
        else -> PURPLE
    }

    private fun paint(color: Int, size: Float, bold: Boolean = false, align: Paint.Align = Paint.Align.LEFT) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        textSize = size
        typeface = if (bold) Typeface.create(Typeface.DEFAULT, Typeface.BOLD) else Typeface.DEFAULT
        textAlign = align
    }

    fun render(card: ShareCard): Bitmap {
        val bmp = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(BG)
        val accent = verdictColor(card.overall)
        val pad = 72f

        // Blip mark and date.
        drawMark(c, pad, 96f, accent)
        c.drawText("Blip", pad + 70f, 112f, paint(TEXT, 52f, true))
        c.drawText(card.date, WIDTH - pad, 108f, paint(MUTED, 34f, align = Paint.Align.RIGHT))

        // Verdict.
        val panel = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = PANEL }
        c.drawRoundRect(RectF(pad, 170f, WIDTH - pad, 400f), 40f, 40f, panel)
        c.drawRoundRect(RectF(pad, 170f, pad + 16f, 400f), 8f, 8f, Paint().apply { color = accent })
        c.drawText(fit(card.title, 80f, WIDTH - 2 * pad - 80f, true), pad + 48f, 290f, paint(accent, 80f, true))
        c.drawText(L.tf("Target %@", LineText.target(card.target)) + " · " + linkLine(card), pad + 48f, 355f, paint(MUTED, 38f))

        // Big figures.
        val colW = (WIDTH - 2 * pad) / 2
        for ((i, pair) in listOf(L.t("Download") to card.downMbps, L.t("Upload") to card.upMbps).withIndex()) {
            val x = pad + i * colW
            c.drawText(pair.first, x, 500f, paint(MUTED, 38f))
            val (num, unit) = split(pair.second)
            c.drawText(num, x, 620f, paint(if (i == 0) GREEN else BLUE, 120f, true))
            c.drawText(unit, x, 680f, paint(MUTED, 38f))
        }

        // Tiles.
        val tiles = listOf(
            L.t("Latency") to LineText.ms(card.latencyMs),
            L.t("Jitter") to LineText.ms(card.jitterMs),
            L.t("Loss") to LineText.lossText(card.lossPct),
        )
        val gap = 24f
        val tw = (WIDTH - 2 * pad - 2 * gap) / 3
        for ((i, t) in tiles.withIndex()) {
            val x = pad + i * (tw + gap)
            c.drawRoundRect(RectF(x, 740f, x + tw, 900f), 28f, 28f, panel)
            c.drawText(t.first, x + 28f, 796f, paint(MUTED, 32f))
            c.drawText(fit(t.second, 44f, tw - 56f, true), x + 28f, 866f, paint(TEXT, 44f, true))
        }

        // Graph.
        c.drawRoundRect(RectF(pad, 940f, WIDTH - pad, 1200f), 28f, 28f, panel)
        drawGraph(c, RectF(pad + 28f, 968f, WIDTH - pad - 28f, 1172f), card.graphDown, card.graphUp)

        // Footer: the person's label, if any.
        if (card.label.isNotBlank()) {
            c.drawText(fit(card.label, 40f, WIDTH - 2 * pad, true), pad, 1274f, paint(TEXT, 40f, true))
        } else {
            c.drawText(L.t("Cable qualification with Blip"), pad, 1274f, paint(MUTED, 34f))
        }
        return bmp
    }

    private fun linkLine(card: ShareCard): String = when {
        card.wifi -> L.t("Wi-Fi")
        card.linkMbps != null -> LineText.gbit(card.linkMbps.toDouble()) + if (card.fullDuplex == true) " · " + L.t("full duplex") else ""
        else -> L.t("Link speed unreadable")
    }

    /** "9.41" and "Gbit/s" for a figure; dashes when it wasn't measured. */
    fun split(mbps: Double?): Pair<String, String> {
        if (mbps == null) return "—" to ""
        return if (mbps >= 1000) String.format(Locale.US, "%.2f", mbps / 1000) to "Gbit/s"
        else String.format(Locale.US, "%.0f", mbps) to "Mbit/s"
    }

    private fun fit(text: String, size: Float, maxWidth: Float, bold: Boolean): String {
        val p = paint(TEXT, size, bold)
        if (p.measureText(text) <= maxWidth) return text
        var s = text
        while (s.length > 1 && p.measureText("$s…") > maxWidth) s = s.dropLast(1)
        return "$s…"
    }

    private fun drawMark(c: Canvas, x: Float, y: Float, color: Int) {
        // A blip: a flat line with one sharp pulse.
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = 8f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val path = Path().apply {
            moveTo(x, y)
            lineTo(x + 16f, y)
            lineTo(x + 28f, y - 36f)
            lineTo(x + 42f, y + 26f)
            lineTo(x + 52f, y)
            lineTo(x + 60f, y)
        }
        c.drawPath(path, p)
    }

    private fun drawGraph(c: Canvas, r: RectF, down: List<Double>, up: List<Double>) {
        val hi = ((down + up).maxOrNull() ?: 1.0).coerceAtLeast(1.0)
        for ((values, color) in listOf(down to GREEN, up to BLUE)) {
            if (values.size < 2) continue
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                style = Paint.Style.STROKE
                strokeWidth = 6f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }
            val path = Path()
            values.forEachIndexed { i, v ->
                val x = r.left + r.width() * i / (values.size - 1)
                val y = r.bottom - (v / hi).toFloat().coerceIn(0f, 1f) * r.height()
                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            c.drawPath(path, p)
        }
        c.drawLine(r.left, r.bottom, r.right, r.bottom, Paint().apply { color = MUTED; alpha = 80; strokeWidth = 2f })
    }
}
