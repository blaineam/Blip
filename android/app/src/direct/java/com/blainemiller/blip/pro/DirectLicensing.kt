package com.blainemiller.blip.pro

import android.annotation.SuppressLint
import android.content.SharedPreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONException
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

/** Where the licence, the stored revocation list and the checkouts not claimed yet (oldest first) live. */
interface LicenceStorage {
    var licence: String?
    var revocations: String?
    var sessions: List<String>
}

class PrefsLicenceStorage(private val prefs: SharedPreferences) : LicenceStorage {
    override var licence: String?
        get() = prefs.getString("licence", null)
        set(v) = prefs.edit().putString("licence", v).apply()
    override var revocations: String?
        get() = prefs.getString("revocations", null)
        set(v) = prefs.edit().putString("revocations", v).apply()
    // One id per line. Written at once: it has to be on disk before the browser opens.
    override var sessions: List<String>
        get() = prefs.getString("sessions", null).orEmpty().lines().filter { it.isNotBlank() }
        @SuppressLint("ApplySharedPref")
        set(v) {
            prefs.edit().putString("sessions", v.joinToString("\n")).commit()
        }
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

    override val canClaim: Boolean get() = storage.sessions.isNotEmpty()

    @Synchronized
    private fun remember(session: String) {
        storage.sessions = (storage.sessions - session + session).takeLast(KEEP_SESSIONS)
    }

    @Synchronized
    private fun forget(session: String) {
        storage.sessions = storage.sessions - session
    }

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

    override suspend fun startPurchase(): PurchaseStep = withContext(Dispatchers.IO) {
        // An earlier checkout may have been paid by now: pick that up instead of starting another.
        if (canClaim && claimWaiting() == ClaimStep.Accepted) PurchaseStep.AlreadyPaid else openCheckout()
    }

    private fun openCheckout(): PurchaseStep = try {
        val ep = endpoint()
        val body = JSONObject()
            .put("product", License.PRODUCT).put("plan", "pro")
            .put("success_url", returnUrl).put("cancel_url", returnUrl)
        val (status, text) = net.post("${ep.baseUrl}/v1/checkout", null, body.toString())
        val json = JSONObject(text)
        val url = json.optString("url")
        val session = json.optString("session_id")
        if (status == 200 && isCheckoutPage(url) && session.isNotEmpty()) {
            remember(session)
            PurchaseStep.Open(url)
        } else {
            PurchaseStep.Failed("Couldn't start the purchase. Try again in a moment.")
        }
    } catch (_: Exception) {
        PurchaseStep.Failed("Couldn't start the purchase. Try again in a moment.")
    }

    override suspend fun claimPurchase(session: String?): ClaimStep = withContext(Dispatchers.IO) {
        if (session == null) return@withContext claimWaiting()
        val step = claim(session.trim())
        if (step == ClaimStep.Pending) remember(session.trim())
        step
    }

    /** Claims the checkouts started here, oldest first, until one is a licence. */
    private fun claimWaiting(): ClaimStep {
        val waiting = storage.sessions
        if (waiting.isEmpty()) return ClaimStep.Failed("Start the purchase first.")
        return if (waiting.any { claim(it) == ClaimStep.Accepted }) ClaimStep.Accepted else ClaimStep.Pending
    }

    /** One claim. A checkout is forgotten once it is a licence, or when the service no longer knows it. */
    private fun claim(session: String): ClaimStep = try {
        val body = JSONObject().put("session_id", session).put("app", License.APP)
        val (status, text) = net.post("${endpoint().baseUrl}/v1/claim", null, body.toString())
        val json = try { JSONObject(text) } catch (_: JSONException) { JSONObject() }
        when {
            status == 202 -> ClaimStep.Pending
            status == 200 && activate(json.optString("licence")) == Activation.Accepted -> {
                storage.sessions = emptyList()
                ClaimStep.Accepted
            }
            status == 200 -> ClaimStep.Failed("That license key isn't valid for Blip.")
            json.optString("error") in UNKNOWN_SESSION -> {
                forget(session)
                ClaimStep.Failed("That license key isn't valid for Blip.")
            }
            else -> ClaimStep.Failed("The payment isn't confirmed yet. Try again in a moment.")
        }
    } catch (_: Exception) {
        ClaimStep.Failed("The payment isn't confirmed yet. Try again in a moment.")
    }

    override suspend fun sync() = withContext(Dispatchers.IO) {
        if (canClaim) claimWaiting()
        // Nothing stored: nothing to ask. Read as of time 0, for what the licence says and not whether it still unlocks.
        val token = storage.licence ?: return@withContext
        val ep = endpoint()
        val claims = (License.verify(token, 0, ep.keys) as? License.Result.Valid)?.claims ?: return@withContext
        val exp = claims.expires
        if (exp != 0L && nowSeconds() > exp + REFRESH_UNTIL_SECONDS) return@withContext
        try {
            val (status, text) = net.get("${ep.baseUrl}/v1/revocations/${License.PRODUCT}")
            if (status == 200) {
                val next = Revocations.newest(revocations(), Revocations.parse(text, ep.keys))
                if (next.issued > revocations().issued) storage.revocations = text.trim()
            }
        } catch (_: Exception) {
        }
        if (claims.id in revocations().ids) return@withContext
        if (exp == 0L || nowSeconds() + REFRESH_WINDOW_SECONDS < exp) return@withContext
        try {
            val (status, text) = net.post("${ep.baseUrl}/v1/licence/refresh", token.trim(), JSONObject().put("app", License.APP).toString())
            if (status == 200) {
                val fresh = JSONObject(text).optString("licence")
                // Only in place of the licence it was traded for: another may have been entered meanwhile.
                if (verify(fresh) is License.Result.Valid && storage.licence == token) storage.licence = fresh.trim()
            }
        } catch (_: Exception) {
        }
    }

    companion object {
        const val REFRESH_WINDOW_SECONDS = 7L * 24 * 3600

        /** For how long after expiry the service still trades a licence for a fresh one. */
        const val REFRESH_UNTIL_SECONDS = 30L * 24 * 3600

        /** How many unclaimed checkouts are kept; the oldest goes first. */
        private const val KEEP_SESSIONS = 5

        /** Not a session the service hands a Blip licence out for (any more: it does for 7 days). */
        private val UNKNOWN_SESSION = setOf("unknown_session", "app_not_in_product")

        /** Stripe's payment page: the only address the app opens from the service's answer. */
        internal fun isCheckoutPage(url: String): Boolean =
            url.startsWith("https://") && url.all { it in '!'..'~' } &&
                url.removePrefix("https://").split('/', '?', '#').first() == "checkout.stripe.com"

        /** Where checkout sends people back to; the app claims the session itself, so the page needs no code. */
        const val RETURN_URL = "https://wemiller.com/blip/"
    }
}
