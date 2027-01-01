package com.blainemiller.blip

import com.blainemiller.blip.pro.Activation
import com.blainemiller.blip.pro.ClaimStep
import com.blainemiller.blip.pro.DirectLicensing
import com.blainemiller.blip.pro.Endpoints
import com.blainemiller.blip.pro.License
import com.blainemiller.blip.pro.LicenceNet
import com.blainemiller.blip.pro.LicenceStorage
import com.blainemiller.blip.pro.PurchaseStep
import com.blainemiller.blip.pro.Revocations
import com.blainemiller.blip.pro.Source
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.Signature
import java.util.Base64

/** Licences from the shared licensing service: pins, claims, revocation, grace, refresh, purchase (direct build only). */
class LicenceTest {
    private fun b64(bytes: ByteArray) = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    private fun newKey(): KeyPair = KeyPairGenerator.getInstance("Ed25519").generateKeyPair()
    private fun publicOf(key: KeyPair) = b64(key.public.encoded.takeLast(32).toByteArray())
    private fun sign(key: KeyPair, text: String) =
        b64(Signature.getInstance("Ed25519").run { initSign(key.private); update(text.toByteArray()); sign() })

    private val now = 1_800_000_000L
    private val key = newKey()
    private val keys = listOf(publicOf(key))

    private fun claims(p: String = "blip-android", f: String = "[\"pro\"]", v: Int = 1, id: String = "lic_1", a: String = "acct_1", exp: Long = now + 1000) =
        """{"v":$v,"id":"$id","p":"$p","f":$f,"a":"$a","iat":1700000000,"exp":$exp,"h":"j***@example.com"}"""

    private fun mint(json: String = claims(), prefix: String = "BLP1", signer: KeyPair = key): String {
        val signed = "$prefix.${b64(json.toByteArray())}"
        return "$signed.${sign(signer, signed)}"
    }

    private fun verify(token: String, at: Long = now, revoked: Set<String> = emptySet()) = License.verify(token, at, keys, revoked)

    @Test
    fun pinsComeFromTheEndpointsFileAndReleaseUsesLive() {
        val test = Endpoints.parse(env = "test")
        val live = Endpoints.parse(env = "live")
        assertEquals("https://licensed-test.wemiller.com", test.baseUrl)
        assertEquals("https://licensed.wemiller.com", live.baseUrl)
        for (e in listOf(test, live)) {
            assertTrue(e.keys.isNotEmpty())
            e.keys.forEach { assertEquals(32, Base64.getUrlDecoder().decode(it).size) }
        }
        assertTrue(test.keys.intersect(live.keys.toSet()).isEmpty())
        // The service has been live since 2026-12-13: the shipped default is the live service and key, never the test one.
        assertEquals("live", Endpoints.active().name)
        assertEquals("https://licensed.wemiller.com", Endpoints.active().baseUrl)
        assertEquals(live.keys, Endpoints.active().keys)
        assertTrue(Endpoints.active().keys.intersect(test.keys.toSet()).isEmpty())
        // The first design's single issuer key is gone.
        assertFalse(Endpoints.RAW.contains("SigdiZ4tG9fr8ChOcbqfGXfmQS3iuk92VtxJw0GGdJ4"))
    }

    @Test
    fun aGoodLicenceVerifiesAndOnlyForThisApp() {
        val v = verify(mint()) as License.Result.Valid
        assertEquals("lic_1", v.claims.id)
        assertEquals("j***@example.com", v.claims.holder)
        assertFalse(v.grace)
        assertTrue(verify("  ${mint()}\n") is License.Result.Valid)
        assertTrue(verify(mint(claims(f = "[\"all\"]", exp = 0))) is License.Result.Valid)
        // The desktop app's licence, another product's, and the old single-string format are not accepted.
        assertEquals(License.Result.WrongProduct, verify(mint(claims(p = "blip-desktop"))))
        assertEquals(License.Result.WrongProduct, verify(mint(claims(p = "enterspace"))))
        assertEquals(License.Result.WrongProduct, verify(mint(claims(f = "[\"lite\"]"))))
        assertEquals(License.Result.WrongProduct, verify(mint(prefix = "ESL1")))
    }

    @Test
    fun refusals() {
        val good = mint()
        val (prefix, payload, sig) = good.split('.')
        assertEquals(License.Result.BadSignature, verify("$prefix.${b64(claims(f = "[\"all\"]").toByteArray())}.$sig"))
        assertEquals(License.Result.BadSignature, verify("$prefix.$payload.${sig.replaceRange(0, 1, if (sig[0] == 'A') "B" else "A")}"))
        assertEquals(License.Result.BadSignature, verify(mint(signer = newKey())))
        // Signed by the old issuer key (not a pin) never verifies against the Worker's pins.
        assertEquals(License.Result.BadSignature, License.verify(good, now))
        assertEquals(License.Result.Malformed, verify(mint(claims(v = 2))))
        assertEquals(License.Result.Malformed, verify(mint(claims(id = ""))))
        assertEquals(License.Result.Malformed, verify(mint(claims(a = ""))))
        assertEquals(License.Result.Malformed, verify(mint("not json")))
        for (junk in listOf("", "BLP1", "BLP1.a", "BLP1.a.b.c", "BLP1.***.***", "not a key")) {
            assertFalse(junk, verify(junk) is License.Result.Valid)
        }
    }

    @Test
    fun graceCoversAMissedRefreshForSevenDays() {
        val tok = mint(claims(exp = 1000))
        assertFalse((verify(tok, 999) as License.Result.Valid).grace)
        assertTrue((verify(tok, 1000) as License.Result.Valid).grace)
        assertTrue((verify(tok, 1000 + License.GRACE_SECONDS - 1) as License.Result.Valid).grace)
        assertEquals(License.Result.Expired, verify(tok, 1000 + License.GRACE_SECONDS))
    }

    @Test
    fun aRevokedLicenceStopsUnlocking() {
        assertEquals(License.Result.Revoked, verify(mint(), revoked = setOf("lic_1")))
        assertTrue(verify(mint(), revoked = setOf("lic_other")) is License.Result.Valid)
    }

    private fun list(iat: Long, vararg ids: String, signer: KeyPair = key, prefix: String = "BLPR1"): String {
        val body = """{"iat":$iat,"ids":[${ids.joinToString(",") { "\"$it\"" }}]}"""
        val signed = "$prefix.${b64(body.toByteArray())}"
        return "$signed.${sign(signer, signed)}"
    }

    @Test
    fun theRevocationListKeepsOnlyNewerValidlySignedLists() {
        val one = Revocations.parse(list(10, "lic_1"), keys)!!
        assertEquals(Revocations(10, setOf("lic_1")), one)
        assertEquals(one, Revocations.newest(one, Revocations.parse(list(10), keys)))
        assertEquals(one, Revocations.newest(one, Revocations.parse(list(9), keys)))
        assertEquals(2, Revocations.newest(one, Revocations.parse(list(11, "lic_1", "lic_2"), keys)).ids.size)
        assertNull(Revocations.parse(list(10, "lic_1", signer = newKey()), keys))
        assertNull(Revocations.parse(list(10, "lic_1", prefix = "BLP1"), keys))
        assertNull(Revocations.parse("junk", keys))
        assertEquals(one, Revocations.newest(one, null))
    }

    private class Storage(override var licence: String? = null, override var revocations: String? = null, override var sessions: List<String> = emptyList()) : LicenceStorage

    private class FakeNet(var responses: (String, String) -> Pair<Int, String>) : LicenceNet {
        val calls = mutableListOf<String>()
        override fun get(url: String) = responses("GET", url).also { calls += "GET $url" }
        override fun post(url: String, bearer: String?, json: String): Pair<Int, String> {
            calls += "POST $url bearer=${bearer != null} $json"
            return responses("POST", url)
        }
    }

    private fun endpoint() = Endpoints.Endpoint("test", "https://w.example", keys)
    private fun licensing(storage: Storage, net: LicenceNet, clock: () -> Long = { now }) =
        DirectLicensing(storage, net, clock, ::endpoint, "https://example.com/back")

    @Test
    fun theProviderUnlocksOnlyWithAGoodNotRevokedLicence() = runBlocking {
        val storage = Storage()
        val l = licensing(storage, FakeNet { _, _ -> 500 to "" })
        assertNull(l.grant())
        assertEquals(Activation.Invalid, l.activate("nope"))
        assertEquals(Activation.Invalid, l.activate(mint(claims(p = "blip-desktop"))))
        assertEquals(Activation.Expired, l.activate(mint(claims(exp = 1000))))
        assertNull(storage.licence)
        assertEquals(Activation.Accepted, l.activate(mint()))
        assertEquals(Source.License, l.grant())
        assertEquals(Source.License, l.cachedGrant())
        // A newer signed list that revokes it ends it, without any network call failing it first.
        storage.revocations = list(5, "lic_1")
        assertNull(l.grant())
        assertEquals(Activation.Revoked, l.activate(mint()))
    }

    @Test
    fun syncRefreshesNearExpiryAndNeverRemovesOnFailure() = runBlocking {
        val near = mint(claims(id = "lic_n", exp = now + 3600))
        val fresh = mint(claims(id = "lic_n2", exp = now + 14 * 24 * 3600))
        val storage = Storage(licence = near)
        val net = FakeNet { m, url -> if (m == "POST" && url.endsWith("/v1/licence/refresh")) 200 to """{"licence":"$fresh"}""" else 500 to "" }
        licensing(storage, net).sync()
        assertEquals(fresh, storage.licence)
        assertTrue(net.calls.any { it.contains("/v1/licence/refresh") && it.contains("bearer=true") && it.contains("blip-android") })
        // Far from expiry: no refresh call.
        val far = Storage(licence = mint(claims(exp = now + 12 * 24 * 3600)))
        val farNet = FakeNet { _, _ -> 500 to "" }
        licensing(far, farNet).sync()
        assertTrue(farNet.calls.none { it.contains("refresh") })
        // A refresh that returns junk, a server error or no network all keep the stored licence.
        for (answer in listOf<(String, String) -> Pair<Int, String>>({ _, _ -> 200 to """{"licence":"BLP1.x.y"}""" }, { _, _ -> 503 to "" }, { _, _ -> throw java.io.IOException("offline") })) {
            val s = Storage(licence = near)
            licensing(s, FakeNet(answer)).sync()
            assertEquals(near, s.licence)
        }
        // A key entered or removed while the service was answering is the newer choice.
        val entered = mint(claims(id = "lic_new", exp = now + 300 * 24 * 3600))
        for (newer in listOf(entered, null)) {
            val s = Storage(licence = near)
            licensing(s, FakeNet { m, _ -> if (m == "POST") { s.licence = newer; 200 to """{"licence":"$fresh"}""" } else 500 to "" }).sync()
            assertEquals(newer, s.licence)
        }
        // The signed list is fetched and kept when valid.
        val s = Storage(licence = near)
        val listText = list(7, "lic_other")
        licensing(s, FakeNet { m, url -> if (m == "GET" && url.endsWith("/v1/revocations/blip")) 200 to listText else 500 to "" }).sync()
        assertEquals(listText, s.revocations)
    }

    @Test
    fun purchaseStartsACheckoutAndClaimsIt() = runBlocking {
        val storage = Storage()
        var pending = false
        val net = FakeNet { _, url ->
            when {
                url.endsWith("/v1/checkout") -> 200 to """{"url":"https://checkout.stripe.com/c/pay/x","session_id":"cs_1"}"""
                url.endsWith("/v1/claim") -> if (pending) 202 to """{"status":"pending"}""" else 200 to """{"licence":"${mint()}"}"""
                else -> 500 to ""
            }
        }
        val l = licensing(storage, net)
        assertEquals(ClaimStep.Failed("Start the purchase first."), l.claimPurchase())
        assertEquals(PurchaseStep.Open("https://checkout.stripe.com/c/pay/x"), l.startPurchase())
        assertTrue(l.canClaim)
        val body = net.calls.first { it.contains("/v1/checkout") }
        assertTrue(body.contains("\"product\":\"blip\"") && body.contains("\"plan\":\"pro\""))
        assertFalse("no price is sent or shown by the app", body.contains("price"))
        pending = true
        assertEquals(ClaimStep.Pending, l.claimPurchase())
        pending = false
        assertEquals(ClaimStep.Accepted, l.claimPurchase())
        assertNotNull(storage.licence)
        assertFalse(l.canClaim)
        assertTrue(net.calls.last().contains("blip-android"))
        assertTrue(licensing(Storage(), FakeNet { _, _ -> throw java.io.IOException("x") }).startPurchase() is PurchaseStep.Failed)
    }

    /** Answers a claim by its session: paid, gone, down, or still pending. */
    private inner class Till(private val url: String = "https://checkout.stripe.com/c/pay/x") : LicenceNet {
        val asked = mutableListOf<String>()
        val threads = mutableSetOf<Thread>()
        override fun get(url: String): Pair<Int, String> = 500 to ""
        override fun post(url: String, bearer: String?, json: String): Pair<Int, String> {
            threads += Thread.currentThread()
            if (url.endsWith("/v1/checkout")) return 200 to JSONObject().put("url", this.url).put("session_id", "cs_new").toString()
            val session = JSONObject(json).optString("session_id").also { asked += it }
            return when {
                "paid" in session -> 200 to """{"licence":"${mint(claims(exp = 0))}"}"""
                "gone" in session -> 404 to """{"error":"unknown_session"}"""
                "down" in session -> throw java.io.IOException("offline")
                else -> 202 to """{"status":"pending"}"""
            }
        }
    }

    @Test
    fun aPurchasePaidWhileBlipWasClosedIsClaimedByItself() = runBlocking {
        val storage = Storage(sessions = listOf("cs_open", "cs_gone", "cs_down", "cs_paid"))
        val l = licensing(storage, Till())
        assertTrue(l.canClaim)
        l.sync()
        assertEquals(Source.License, l.grant())
        assertFalse(l.canClaim)
        // Only what the service no longer knows is dropped while nothing is paid.
        val waiting = Storage(sessions = listOf("cs_open", "cs_gone", "cs_down"))
        licensing(waiting, Till()).sync()
        assertEquals(listOf("cs_open", "cs_down"), waiting.sessions)
    }

    @Test
    fun aSecondBuyKeepsTheFirstPurchase() = runBlocking {
        val storage = Storage(sessions = listOf("cs_open"))
        assertTrue(licensing(storage, Till()).startPurchase() is PurchaseStep.Open)
        assertEquals(listOf("cs_open", "cs_new"), storage.sessions)
        val paid = Storage(sessions = listOf("cs_paid"))
        assertEquals(PurchaseStep.AlreadyPaid, licensing(paid, Till()).startPurchase())
        assertNotNull(paid.licence)
    }

    @Test
    fun aTypedCheckoutIdIsClaimed() = runBlocking {
        val storage = Storage()
        val l = licensing(storage, Till())
        assertEquals(ClaimStep.Pending, l.claimPurchase(" cs_open "))
        assertEquals("kept, to be claimed once it is paid", listOf("cs_open"), storage.sessions)
        assertEquals(ClaimStep.Failed("That license key isn't valid for Blip."), l.claimPurchase("cs_gone"))
        assertEquals(ClaimStep.Accepted, l.claimPurchase("cs_paid"))
        assertEquals(Source.License, l.grant())
    }

    /** The sheet calls these from the main thread, where Android refuses network use. */
    @Test
    fun buyingAndClaimingLeaveTheCallersThread() = runBlocking {
        val till = Till()
        val l = licensing(Storage(), till)
        l.startPurchase()
        l.claimPurchase()
        l.claimPurchase("cs_open")
        assertEquals(listOf("cs_new", "cs_open"), till.asked)
        assertFalse(Thread.currentThread() in till.threads)
    }

    @Test
    fun syncCallsNothingWithoutALicenceOrAPurchase() = runBlocking {
        val net = FakeNet { _, _ -> 500 to "" }
        licensing(Storage(), net).sync()
        assertEquals(emptyList<String>(), net.calls)
    }

    @Test
    fun syncRefreshesPastTheGraceForAsLongAsTheServiceDoes() = runBlocking {
        val day = 24L * 3600
        val fresh = mint(claims(id = "lic_new", exp = now + 14 * day))
        fun net() = FakeNet { m, _ -> if (m == "POST") 200 to """{"licence":"$fresh"}""" else 500 to "" }
        for (days in listOf(1L, 8L, 29L)) {
            val s = Storage(licence = mint(claims(exp = now - days * day)))
            licensing(s, net()).sync()
            assertEquals("$days days past its date", fresh, s.licence)
        }
        val old = net()
        licensing(Storage(licence = mint(claims(exp = now - 31 * day))), old).sync()
        assertEquals(emptyList<String>(), old.calls)
        // A withdrawn licence is not refreshed.
        val gone = Storage(licence = mint(claims(id = "lic_gone", exp = now - day)), revocations = list(5, "lic_gone"))
        val goneNet = net()
        licensing(gone, goneNet).sync()
        assertTrue(goneNet.calls.none { it.contains("refresh") })
    }

    @Test
    fun onlyStripesCheckoutPageIsOpened() = runBlocking {
        for (url in listOf(
            "http://checkout.stripe.com/x", "https://checkout.stripe.com.example.com/x", "https://checkout.stripe.com@example.com/x",
            "https://checkout.stripe.com:8443/x", "https://example.com/checkout.stripe.com", "https://checkout.stripe.com/x y", "intent://x", "",
        )) {
            val storage = Storage()
            assertTrue(url, licensing(storage, Till(url)).startPurchase() is PurchaseStep.Failed)
            assertEquals(emptyList<String>(), storage.sessions)
        }
    }
}
