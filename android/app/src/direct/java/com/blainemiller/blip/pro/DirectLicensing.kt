package com.blainemiller.blip.pro

import android.content.SharedPreferences
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** One HTTP exchange: (status, body). Throws on a transport failure. */
interface LicenceNet {
    fun get(url: String): Pair<Int, String>
    fun post(url: String, bearer: String?, json: String): Pair<Int, String>
}

/** The real transport. */
object UrlNet : LicenceNet {
    override fun get(url: String) = call(url, "GET", null, null)
    override fun post(url: String, bearer: String?, json: String) = call(url, "POST", bearer, json)

    private fun call(url: String, method: String, bearer: String?, json: String?): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            bearer?.let { c.setRequestProperty("Authorization", "Bearer $it") }
            if (json != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(json.toByteArray()) }
            }
            val code = c.responseCode
            val stream = if (code >= 400) c.errorStream else c.inputStream
            return code to (stream?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            c.disconnect()
        }
    }
}

/** Where the licence, the stored revocation list and the claimable checkout live. */
interface LicenceStorage {
    var licence: String?
    var revocations: String?
    var session: String?
}

class PrefsLicenceStorage(private val prefs: SharedPreferences) : LicenceStorage {
    override var licence: String?
        get() = prefs.getString("licence", null)
        set(v) = prefs.edit().putString("licence", v).apply()
    override var revocations: String?
        get() = prefs.getString("revocations", null)
        set(v) = prefs.edit().putString("revocations", v).apply()
    // Kept on disk: Android may close Blip while the person pays in the browser, and the payment
    // must still be claimable after that.
    override var session: String?
        get() = prefs.getString("session", null)
        set(v) = prefs.edit().putString("session", v).apply()
}

fun createLicensing(prefs: SharedPreferences): Licensing? = DirectLicensing(PrefsLicenceStorage(prefs))

/**
 * Blip Pro through the shared licensing service. Offline verification is the only thing that
 * unlocks; the network is used to buy, to claim a paid checkout, to refresh a near-expiry licence
 * and to fetch the signed revocation list, and no failure here ever removes a stored licence.
 */
class DirectLicensing(
    private val storage: LicenceStorage,
    private val net: LicenceNet = UrlNet,
    private val nowSeconds: () -> Long = { System.currentTimeMillis() / 1000 },
    private val endpoint: () -> Endpoints.Endpoint = Endpoints::active,
    private val returnUrl: String = RETURN_URL,
) : Licensing {
    override fun cachedGrant(): Source? = check()
    override suspend fun grant(): Source? = check()

    override val canClaim: Boolean get() = storage.session != null

    private fun revocations(): Revocations =
        storage.revocations?.let { Revocations.parse(it, endpoint().keys) } ?: Revocations.EMPTY

    private fun verify(token: String): License.Result =
        License.verify(token, nowSeconds(), endpoint().keys, revocations().ids)

    private fun check(): Source? {
        val token = storage.licence ?: return null
        return if (verify(token) is License.Result.Valid) Source.License else null
    }

    /** The stored licence's claims while it unlocks, for display (the masked holder). */
    fun claims(): License.Claims? = (storage.licence?.let(::verify) as? License.Result.Valid)?.claims

    override fun activate(token: String): Activation = when (verify(token)) {
        is License.Result.Valid -> Activation.Accepted.also { storage.licence = token.trim() }
        License.Result.Expired -> Activation.Expired
        License.Result.Revoked -> Activation.Revoked
        else -> Activation.Invalid
    }

    override suspend fun startPurchase(): PurchaseStep = try {
        val ep = endpoint()
        val body = JSONObject()
            .put("product", License.PRODUCT).put("plan", "pro")
            .put("success_url", returnUrl).put("cancel_url", returnUrl)
        val (status, text) = net.post("${ep.baseUrl}/v1/checkout", null, body.toString())
        val json = JSONObject(text)
        if (status == 200 && json.has("url") && json.has("session_id")) {
            storage.session = json.getString("session_id")
            PurchaseStep.Open(json.getString("url"))
        } else {
            PurchaseStep.Failed("Couldn't start the purchase. Try again in a moment.")
        }
    } catch (_: Exception) {
        PurchaseStep.Failed("Couldn't start the purchase. Try again in a moment.")
    }

    override suspend fun claimPurchase(): ClaimStep {
        val session = storage.session ?: return ClaimStep.Failed("Start the purchase first.")
        return try {
            val body = JSONObject().put("session_id", session).put("app", License.APP)
            val (status, text) = net.post("${endpoint().baseUrl}/v1/claim", null, body.toString())
            when (status) {
                202 -> ClaimStep.Pending
                200 -> {
                    val token = JSONObject(text).optString("licence")
                    if (activate(token) == Activation.Accepted) {
                        storage.session = null
                        ClaimStep.Accepted
                    } else {
                        ClaimStep.Failed("That license key isn't valid for Blip.")
                    }
                }
                else -> ClaimStep.Failed("The payment isn't confirmed yet. Try again in a moment.")
            }
        } catch (_: Exception) {
            ClaimStep.Failed("The payment isn't confirmed yet. Try again in a moment.")
        }
    }

    override suspend fun sync() {
        val ep = endpoint()
        try {
            val (status, text) = net.get("${ep.baseUrl}/v1/revocations/${License.PRODUCT}")
            if (status == 200) {
                val next = Revocations.newest(revocations(), Revocations.parse(text, ep.keys))
                if (next.issued > revocations().issued) storage.revocations = text.trim()
            }
        } catch (_: Exception) {
        }
        val token = storage.licence ?: return
        val valid = verify(token) as? License.Result.Valid ?: return
        val exp = valid.claims.expires
        if (exp == 0L || nowSeconds() + REFRESH_WINDOW_SECONDS < exp) return
        try {
            val (status, text) = net.post("${ep.baseUrl}/v1/licence/refresh", token.trim(), JSONObject().put("app", License.APP).toString())
            if (status == 200) {
                val fresh = JSONObject(text).optString("licence")
                // The answer can take a while. A key entered or removed meanwhile is the newer choice.
                if (storage.licence == token && verify(fresh) is License.Result.Valid) storage.licence = fresh.trim()
            }
        } catch (_: Exception) {
        }
    }

    companion object {
        const val REFRESH_WINDOW_SECONDS = 7L * 24 * 3600

        /** Where checkout sends people back to; the app claims the session itself, so the page needs no code. */
        const val RETURN_URL = "https://wemiller.com/blip/"
    }
}
