package com.blainemiller.blip

import com.blainemiller.blip.pro.ProCopy
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/** What the direct build says about Blip Pro, in every language. The Google Play edition says nothing of it. */
class ProCopyTest {
    private val locales = listOf("de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans")

    private fun catalog(): Pair<List<String>, JSONObject> {
        val json = JSONObject(File("src/main/assets/strings.json").readText())
        val langs = json.getJSONArray("langs").let { a -> List(a.length()) { a.getString(it) } }
        return langs to json.getJSONObject("strings")
    }

    @Test
    fun supportNoteExistsInAllNineLocales() {
        val (langs, strings) = catalog()
        assertEquals(locales, langs)
        // English is the key itself; the other eight are translations of it.
        val row = strings.getJSONArray(ProCopy.SUPPORT_NOTE)
        assertEquals(8, row.length())
        for ((i, lang) in locales.withIndex()) {
            val text = row.getString(i)
            assertTrue("$lang: missing", text.length > 100)
            assertNotEquals("$lang: untranslated", ProCopy.SUPPORT_NOTE, text)
            assertTrue("$lang: names the app", text.contains("Blip"))
            assertTrue("$lang: names the count", text.contains("24"))
        }
    }

    @Test
    fun supportNoteMatchesTheSpec() {
        // The same sentence, in the spec and in every language the catalog carries.
        val spec = File("../../docs/PRO.md")
        assumeTrue(spec.exists())
        assertTrue(spec.readText().contains(ProCopy.SUPPORT_NOTE))
    }

    @Test
    fun everyProStringIsTranslated() {
        val (_, strings) = catalog()
        val keys = listOf(
            "Blip Pro", "What Blip Pro adds", "Pro", "License key", "Paste your license key", "Activate",
            "That license key isn't valid for Blip.", "That license key has expired.", "License key accepted. Thank you!",
            "You have Blip Pro.", "Unlocked by your purchase.",
            "Unlocked by your license key.", "Unlocked by Miller Suite.",
            "A full device snapshot file to share or save", "Unlock Blip Pro",
            "You have used today's 2 free speed tests. Blip Pro removes the limit.",
            "Qualify a wired link against any iperf3 server and share the result card. The Cable Speed Test is part of Blip Pro.",
            "Live traceroute with loss and latency for every hop, and a city and country for each one. Traceroute is part of Blip Pro; ping stays free.",
            "Cable Speed Test", "Traceroute",
            "More than 2 speed tests a day (internet and disk are counted separately)", "The Cable Speed Test and its share card",
            "Traceroute, with city and country for every hop from an offline location database",
            "Disk speed tests on SD cards and USB drives",
            "Launcher shortcuts that run a benchmark or a speed test, or share a snapshot", ProCopy.FREE_NOTE,
        )
        for (key in keys) {
            val row = strings.getJSONArray(key)
            for (i in locales.indices) assertTrue("$key → ${locales[i]}", row.getString(i).isNotBlank())
        }
    }
}
