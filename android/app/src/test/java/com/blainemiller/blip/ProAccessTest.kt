package com.blainemiller.blip

import com.blainemiller.blip.pro.Ed25519
import com.blainemiller.blip.pro.Entitlement
import com.blainemiller.blip.pro.EntitlementProvider
import com.blainemiller.blip.pro.Feature
import com.blainemiller.blip.pro.FreeFeatures
import com.blainemiller.blip.pro.License
import com.blainemiller.blip.pro.LicenseProvider
import com.blainemiller.blip.pro.LicenseStore
import com.blainemiller.blip.pro.MemoryAllowanceStore
import com.blainemiller.blip.pro.ProCopy
import com.blainemiller.blip.pro.Source
import com.blainemiller.blip.pro.SpeedAllowance
import com.blainemiller.blip.pro.SpeedKind
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.Signature
import java.util.Base64
import java.util.Calendar
import java.util.TimeZone

/** Blip Pro's pure decisions: the feature table, the daily speed allowance, licence keys, provider union, copy. */
class ProAccessTest {
    // --- feature table ------------------------------------------------------------------------

    @Test
    fun featureTableMatchesTheSpec() {
        // docs/PRO.md, row for row.
        assertEquals(
            listOf(
                "speedTests", "scheduledTests", "cableSpeedTest", "traceroute", "keepAwake", "driveHealth",
                "externalDisks", "customColors", "historyExport", "automation", "processControl",
            ),
            Feature.entries.map { it.id },
        )
        // What Android actually has and gates.
        assertEquals(
            listOf(
                Feature.SpeedTests, Feature.CableSpeedTest, Feature.Traceroute, Feature.ExternalDisks,
                Feature.HistoryExport, Feature.Automation,
            ),
            Feature.gatedOnAndroid,
        )
        // What Android does not have, so nothing can be gated.
        val absent = listOf(Feature.ScheduledTests, Feature.KeepAwake, Feature.DriveHealth, Feature.CustomColors, Feature.ProcessControl)
        for (feature in absent) assertFalse(feature.id, feature.onAndroid)
        assertEquals(Feature.entries.toSet(), (Feature.gatedOnAndroid + absent).toSet())
    }

    @Test
    fun everyFeatureIdIsARowInTheSpec() {
        val spec = File("../../docs/PRO.md")
        assumeTrue(spec.exists())
        val text = spec.readText()
        for (feature in Feature.entries) assertTrue(feature.id, text.contains("| `" + feature.id + "` |"))
    }

    @Test
    fun theFreeBasicsAreNeverFeatures() {
        for (core in listOf("monitors", "bench", "ping", "widgets", "recentResults")) assertTrue(core, core in FreeFeatures.ids)
        assertTrue(FreeFeatures.ids.intersect(Feature.entries.map { it.id }.toSet()).isEmpty())
    }

    // --- the free daily speed allowance ---------------------------------------------------------

    private class Clock(var ms: Long)

    private fun at(zone: TimeZone, y: Int, mo: Int, d: Int, h: Int, mi: Int = 0): Long =
        Calendar.getInstance(zone).apply { clear(); set(y, mo - 1, d, h, mi) }.timeInMillis

    private fun allowance(clock: Clock, pro: () -> Boolean = { false }, zone: TimeZone = TimeZone.getTimeZone("America/Denver")) =
        SpeedAllowance(MemoryAllowanceStore(), pro, { clock.ms }, { zone })

    @Test
    fun twoFreeRunsPerKindPerDay() {
        val zone = TimeZone.getTimeZone("America/Denver")
        val clock = Clock(at(zone, 2026, 12, 10, 9))
        val a = allowance(clock)
        assertEquals(2, SpeedAllowance.FREE_PER_DAY)
        assertTrue(a.canStart(SpeedKind.Internet))
        assertEquals(2, a.remaining(SpeedKind.Internet))
        assertTrue(a.consume(SpeedKind.Internet))
        assertTrue(a.consume(SpeedKind.Internet))
        assertEquals(2, a.used(SpeedKind.Internet))
        assertEquals(0, a.remaining(SpeedKind.Internet))
        assertFalse(a.canStart(SpeedKind.Internet))
        // A spent allowance refuses and does not count the refusal.
        assertFalse(a.consume(SpeedKind.Internet))
        assertEquals(2, a.used(SpeedKind.Internet))
    }

    @Test
    fun internetAndDiskAreCountedSeparately() {
        val clock = Clock(at(TimeZone.getTimeZone("America/Denver"), 2026, 12, 10, 9))
        val a = allowance(clock)
        a.consume(SpeedKind.Internet)
        a.consume(SpeedKind.Internet)
        assertFalse(a.canStart(SpeedKind.Internet))
        assertTrue(a.canStart(SpeedKind.Disk))
        assertEquals(0, a.used(SpeedKind.Disk))
        assertTrue(a.consume(SpeedKind.Disk))
        assertEquals(1, a.remaining(SpeedKind.Disk))
        assertEquals(0, a.remaining(SpeedKind.Internet))
    }

    @Test
    fun theAllowanceResetsAtLocalMidnightNotUtc() {
        val denver = TimeZone.getTimeZone("America/Denver")
        val clock = Clock(at(denver, 2026, 12, 10, 23, 59))
        val a = allowance(clock, zone = denver)
        a.consume(SpeedKind.Internet)
        a.consume(SpeedKind.Internet)
        assertFalse(a.canStart(SpeedKind.Internet))
        // 23:59 local is already tomorrow in UTC (06:59), and still the same day here.
        clock.ms = at(denver, 2026, 12, 10, 23, 59) + 30_000
        assertFalse(a.canStart(SpeedKind.Internet))
        // One minute later it is a new local day.
        clock.ms = at(denver, 2026, 12, 11, 0, 0)
        assertTrue(a.canStart(SpeedKind.Internet))
        assertEquals(0, a.used(SpeedKind.Internet))
        assertTrue(a.consume(SpeedKind.Internet))
        assertEquals(1, a.used(SpeedKind.Internet))
        assertEquals("2026-12-11", SpeedAllowance.dayKey(clock.ms, denver))
    }

    @Test
    fun theCounterSurvivesARestartAndIgnoresGarbage() {
        val clock = Clock(at(TimeZone.getTimeZone("America/Denver"), 2026, 12, 10, 9))
        val store = MemoryAllowanceStore()
        val zone = TimeZone.getTimeZone("America/Denver")
        SpeedAllowance(store, { false }, { clock.ms }, { zone }).consume(SpeedKind.Disk)
        val again = SpeedAllowance(store, { false }, { clock.ms }, { zone })
        assertEquals(1, again.used(SpeedKind.Disk))
        store.write("allowance.disk", "garbage")
        assertEquals(0, again.used(SpeedKind.Disk))
        store.write("allowance.disk", "2026-12-10|-5")
        assertEquals(0, again.used(SpeedKind.Disk))
    }

    @Test
    fun proIsUnlimitedAndCountsNothing() {
        val clock = Clock(at(TimeZone.getTimeZone("America/Denver"), 2026, 12, 10, 9))
        var pro = false
        val a = allowance(clock, { pro })
        a.consume(SpeedKind.Internet)
        a.consume(SpeedKind.Internet)
        assertFalse(a.canStart(SpeedKind.Internet))
        pro = true
        assertTrue(a.canStart(SpeedKind.Internet))
        repeat(10) { assertTrue(a.consume(SpeedKind.Internet)) }
        assertEquals(2, a.used(SpeedKind.Internet))
        // A refund puts the old limit back; today's two are still spent.
        pro = false
        assertFalse(a.canStart(SpeedKind.Internet))
    }

    // --- locked and unlocked behaviours ---------------------------------------------------------

    @Test
    fun lockedMeansNoProviderGrantsAndUnlockedMeansEveryFeature() = runBlocking {
        val locked = Entitlement(listOf(Fake(null)))
        val unlocked = Entitlement(listOf(Fake(Source.License)))
        for (feature in Feature.entries) {
            assertFalse(feature.id, locked.allows(feature))
            assertTrue(feature.id, unlocked.allows(feature))
        }
        // A free user still has the free allowance; a Pro user is never limited by it.
        val clock = Clock(at(TimeZone.getTimeZone("America/Denver"), 2026, 12, 10, 9))
        val free = allowance(clock, { locked.allows(Feature.SpeedTests) })
        val pro = allowance(clock, { unlocked.allows(Feature.SpeedTests) })
        repeat(3) { free.consume(SpeedKind.Internet) }
        repeat(3) { pro.consume(SpeedKind.Internet) }
        assertFalse(free.canStart(SpeedKind.Internet))
        assertTrue(pro.canStart(SpeedKind.Internet))
    }

    // --- licence keys -------------------------------------------------------------------------

    private fun b64(bytes: ByteArray) = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    private fun newKey(): KeyPair = KeyPairGenerator.getInstance("Ed25519").generateKeyPair()

    /** The 32 raw bytes of an Ed25519 public key (the tail of its X.509 encoding), as base64url. */
    private fun publicOf(key: KeyPair) = b64(key.public.encoded.takeLast(32).toByteArray())

    private fun sign(key: KeyPair, text: String): String =
        b64(Signature.getInstance("Ed25519").run { initSign(key.private); update(text.toByteArray()); sign() })

    private fun claims(p: String = "blip", f: String = "pro", v: Int = 1, exp: Long? = null, extra: String = "") =
        """{"v":$v,"id":"k1","p":"$p","f":"$f","iat":1700000000${exp?.let { ",\"exp\":$it" } ?: ""}$extra}"""

    private fun mint(key: KeyPair, json: String = claims(), prefix: String = License.PREFIX): String {
        val signed = "$prefix.${b64(json.toByteArray())}"
        return "$signed.${sign(key, signed)}"
    }

    private val now = 1_750_000_000L

    @Test
    fun embeddedKeyIsAnEd25519PublicKey() {
        assertEquals(32, Base64.getUrlDecoder().decode(License.PUBLIC_KEY).size)
        assertEquals("SigdiZ4tG9fr8ChOcbqfGXfmQS3iuk92VtxJw0GGdJ4", License.PUBLIC_KEY)
    }

    @Test
    fun aGoodKeyVerifies() {
        val key = newKey()
        val result = License.verify(mint(key, claims(f = "all", exp = now + 10, extra = ",\"h\":\"j***@example.com\"")), now, publicOf(key))
        val valid = result as License.Result.Valid
        assertEquals("k1", valid.claims.id)
        assertEquals("all", valid.claims.feature)
        assertEquals("j***@example.com", valid.claims.holder)
        assertEquals(now + 10, valid.claims.expires)
        assertTrue(License.verify(mint(key), now, publicOf(key)) is License.Result.Valid)
        assertTrue(License.verify("  " + mint(key) + "\n", now, publicOf(key)) is License.Result.Valid)
    }

    @Test
    fun refusals() {
        val key = newKey()
        val pub = publicOf(key)
        val good = mint(key)
        val (prefix, payload, sig) = good.split('.')

        // Tampered payload with the old signature.
        val forged = "$prefix.${b64(claims(f = "all", exp = null, extra = ",\"x\":1").toByteArray())}.$sig"
        assertEquals(License.Result.BadSignature, License.verify(forged, now, pub))
        // Tampered signature.
        val flipped = sig.replaceRange(0, 1, if (sig[0] == 'A') "B" else "A")
        assertEquals(License.Result.BadSignature, License.verify("$prefix.$payload.$flipped", now, pub))
        // Signed by someone else.
        assertEquals(License.Result.BadSignature, License.verify(good, now, publicOf(newKey())))
        assertEquals(License.Result.BadSignature, License.verify(good, now)) // the embedded key
        // Expired: at the instant itself, and after.
        val expiring = mint(key, claims(exp = now))
        assertEquals(License.Result.Expired, License.verify(expiring, now, pub))
        assertEquals(License.Result.Expired, License.verify(expiring, now + 1, pub))
        assertTrue(License.verify(expiring, now - 1, pub) is License.Result.Valid)
        // Another product, correctly signed, and a feature that isn't Pro.
        assertEquals(License.Result.WrongProduct, License.verify(mint(key, claims(p = "esl")), now, pub))
        assertEquals(License.Result.WrongProduct, License.verify(mint(key, claims(f = "free")), now, pub))
        // An ESL1 token, validly signed over its own prefix, is not a Blip key.
        assertEquals(License.Result.WrongProduct, License.verify(mint(key, claims(), prefix = "ESL1"), now, pub))
        // ... and neither is a BLP1 token's body relabelled ESL1, or an ESL1 body relabelled BLP1:
        // the signature covers the prefix.
        assertEquals(License.Result.WrongProduct, License.verify("ESL1.$payload.$sig", now, pub))
        val esl = mint(key, claims(), prefix = "ESL1").split('.')
        assertEquals(License.Result.BadSignature, License.verify("BLP1.${esl[1]}.${esl[2]}", now, pub))
        // Garbage.
        for (junk in listOf("", "BLP1", "BLP1.a", "BLP1.a.b.c", "BLP1.***.***", "BLP1.$payload.", "not a key")) {
            assertNotEquals(junk, License.Result.Valid::class, License.verify(junk, now, pub)::class)
        }
        assertEquals(License.Result.Malformed, License.verify("BLP1.a", now, pub))
        assertEquals(License.Result.Malformed, License.verify(mint(key, claims(v = 2)), now, pub))
        assertEquals(License.Result.Malformed, License.verify(mint(key, "not json"), now, pub))
    }

    private class MemoryStore(override var key: String? = null) : LicenseStore

    @Test
    fun licenseProviderKeepsOnlyGoodKeys() = runBlocking {
        val key = newKey()
        var clock = now
        val store = MemoryStore()
        val provider = LicenseProvider(store, { clock }, publicOf(key))
        assertNull(provider.grant())
        assertEquals(License.Result.Malformed, provider.activate("nope"))
        assertEquals(License.Result.WrongProduct, provider.activate(mint(key, claims(p = "esl"))))
        assertNull(store.key)
        assertNull(provider.grant())

        assertTrue(provider.activate(mint(key, claims(exp = now + 100))) is License.Result.Valid)
        assertEquals(Source.License, provider.grant())
        assertEquals(Source.License, provider.cachedGrant())
        // It lapses by itself.
        clock = now + 100
        assertNull(provider.grant())
    }

    // --- Ed25519 ------------------------------------------------------------------------------

    private fun hex(text: String) = text.chunked(2).map { it.toInt(16).toByte() }.toByteArray()

    @Test
    fun ed25519PureMatchesRfc8032AndThePlatform() {
        // RFC 8032 section 7.1, test 1 (empty message).
        val pub = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        val sig = hex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
        assertTrue(Ed25519.verifyPure(pub, ByteArray(0), sig))
        assertEquals(true, Ed25519.verifyPlatform(pub, ByteArray(0), sig))
        assertFalse(Ed25519.verifyPure(pub, byteArrayOf(1), sig))
        assertFalse(Ed25519.verifyPure(pub, ByteArray(0), sig.copyOf().also { it[10] = (it[10].toInt() xor 1).toByte() }))
        // A signature scalar of L or more is refused.
        assertFalse(Ed25519.verifyPure(pub, ByteArray(0), sig.copyOf().also { it[63] = 0x7f }))
        assertFalse(Ed25519.verifyPure(pub.copyOf(31), ByteArray(0), sig))
        assertFalse(Ed25519.verifyPure(pub, ByteArray(0), sig.copyOf(63)))
    }

    @Test
    fun ed25519PureAgreesWithTheJdkOnFreshKeys() {
        repeat(6) { i ->
            val key = newKey()
            val pub = key.public.encoded.takeLast(32).toByteArray()
            val message = "message $i".repeat(i + 1).toByteArray()
            val sig = Signature.getInstance("Ed25519").run { initSign(key.private); update(message); sign() }
            assertTrue(Ed25519.verifyPure(pub, message, sig))
            assertTrue(Ed25519.verify(pub, message, sig))
            assertFalse(Ed25519.verifyPure(pub, message + 1, sig))
        }
    }

    // --- provider union -----------------------------------------------------------------------

    private class Fake(private val answer: Source?, private val fails: Boolean = false) : EntitlementProvider {
        override suspend fun grant(): Source? {
            if (fails) error("billing unreachable")
            return answer
        }

        override fun cachedGrant(): Source? = answer
    }

    @Test
    fun entitlementIsTheUnionOfProviders() = runBlocking {
        assertFalse(Entitlement(emptyList()).allows(Feature.HistoryExport))
        assertFalse(Entitlement(listOf(Fake(null), Fake(null))).allows(Feature.Traceroute))

        // One more provider is the whole way to add the Miller Suite.
        val withSuite = Entitlement(listOf(Fake(null), Fake(Source.Suite)))
        for (feature in Feature.entries) assertTrue(withSuite.allows(feature))
        assertEquals(Source.Suite, withSuite.source.value)

        // Priority order picks the label; a provider that fails does not block the others.
        val mixed = Entitlement(listOf(Fake(null, fails = true), Fake(Source.Store), Fake(Source.Suite)))
        assertEquals(Source.Store, mixed.refresh())
        assertEquals(Source.Store, mixed.source.value)
        // The first provider that grants names the source; a fake Miller Suite provider alone is enough.
        assertEquals(Source.License, Entitlement(listOf(Fake(Source.License), Fake(Source.Suite))).refresh())
        assertEquals(Source.Suite, Entitlement(listOf(Fake(null), Fake(Source.Suite))).refresh())
        assertNull(Entitlement(listOf(Fake(null, fails = true))).refresh())
    }

    @Test
    fun refreshFollowsAProviderThatChanges() = runBlocking {
        var granted: Source? = null
        val live = object : EntitlementProvider {
            override suspend fun grant() = granted
        }
        val entitlement = Entitlement(listOf(live))
        assertFalse(entitlement.allows(Feature.HistoryExport))
        granted = Source.Store
        entitlement.refresh()
        assertTrue(entitlement.allows(Feature.HistoryExport))
        granted = null // a refund
        entitlement.refresh()
        assertFalse(entitlement.allows(Feature.HistoryExport))
    }

    // --- the optional-support note ------------------------------------------------------------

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
