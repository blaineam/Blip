package com.blainemiller.blip.line

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.core.content.FileProvider
import com.blainemiller.blip.L
import com.blainemiller.blip.core.LineReport
import java.io.File
import java.text.DateFormat
import java.util.Date

/** Share-sheet hand-offs for a Line Test result: the card PNG, and the plain-text report. */
object LineShare {
    fun date(now: Date = Date()): String = DateFormat.getDateInstance(DateFormat.MEDIUM).format(now)

    /** Writes the card PNG into the cache (one file, replaced each time) and returns it. */
    fun cardFile(context: Context, r: LineReport, label: String): File {
        val bmp = ShareCardRenderer.render(ShareCard.from(r, label, date()))
        val dir = File(context.cacheDir, "line").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, "Blip-Line-Test.png")
        file.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bmp.recycle()
        return file
    }

    fun shareCard(context: Context, r: LineReport, label: String) {
        val file = cardFile(context, r, label)
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        val send = Intent(Intent.ACTION_SEND)
            .setType("image/png")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(Intent.createChooser(send, L.t("Share card")))
    }

    fun shareReport(context: Context, r: LineReport, label: String) {
        val send = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, LineText.report(r, label, date()))
        context.startActivity(Intent.createChooser(send, L.t("Share report")))
    }
}
