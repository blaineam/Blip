package com.blainemiller.blip.pro

import org.json.JSONException
import org.json.JSONObject
import java.util.Base64

/**
 * Offline licence keys: `BLP1.<base64url JSON claims>.<base64url Ed25519 signature>`, the same
 * layout as Enter Space Light's `ESL1` (internal/license). The signature covers the ASCII text
 * `BLP1.<payload>`, prefix included, so a token minted for another product's prefix can never be
 * replayed here. Claims: `v` (1), `id`, `p` ("blip"), `f` ("pro" or "all"), `iat` (Unix seconds),
 * optional `exp` (Unix seconds) and optional `h` (masked holder).
 */
object License {
    const val PREFIX = "BLP1"
    const val PRODUCT = "blip"

    /** The issuer's Ed25519 public key (base64url, 32 raw bytes), shared with the other apps' keys. */
    const val PUBLIC_KEY = "SigdiZ4tG9fr8ChOcbqfGXfmQS3iuk92VtxJw0GGdJ4"

    data class Claims(val id: String, val product: String, val feature: String, val issuedAt: Long, val expires: Long?, val holder: String?)

    sealed interface Result {
        data class Valid(val claims: Claims) : Result
        data object Malformed : Result
        data object WrongProduct : Result
        data object BadSignature : Result
        data object Expired : Result
    }

    /**
     * Checks [token] against [publicKey] at [nowSeconds]. Never throws: anything that is not a
     * well-formed, correctly signed, unexpired Blip key is one of the refusals.
     */
    fun verify(token: String, nowSeconds: Long, publicKey: String = PUBLIC_KEY): Result {
        val parts = token.trim().split('.')
        if (parts.size != 3) return Result.Malformed
        // A key for another product (ESL1 and so on) is refused before anything else is read.
        if (parts[0] != PREFIX) return Result.WrongProduct
        val signed = "${parts[0]}.${parts[1]}".toByteArray(Charsets.US_ASCII)
        val (key, signature, payload) = try {
            Triple(b64(publicKey), b64(parts[2]), b64(parts[1]))
        } catch (_: IllegalArgumentException) {
            return Result.Malformed
        }
        if (!Ed25519.verify(key, signed, signature)) return Result.BadSignature
        val claims = try {
            val json = JSONObject(String(payload, Charsets.UTF_8))
            if (json.optInt("v", 0) != 1) return Result.Malformed
            Claims(
                id = json.getString("id"),
                product = json.getString("p"),
                feature = json.getString("f"),
                issuedAt = json.getLong("iat"),
                expires = if (json.has("exp") && !json.isNull("exp")) json.getLong("exp") else null,
                holder = json.optString("h").takeIf { it.isNotEmpty() },
            )
        } catch (_: JSONException) {
            return Result.Malformed
        }
        if (claims.product != PRODUCT) return Result.WrongProduct
        if (claims.feature != "pro" && claims.feature != "all") return Result.WrongProduct
        if (claims.expires != null && nowSeconds >= claims.expires) return Result.Expired
        return Result.Valid(claims)
    }

    private fun b64(text: String): ByteArray = Base64.getUrlDecoder().decode(text)
}

/** Where the entered key lives. */
interface LicenseStore {
    var key: String?
}

/** Grants Pro for a stored, valid, unexpired licence key. The sideload build's paid path. */
class LicenseProvider(
    private val store: LicenseStore,
    private val nowSeconds: () -> Long = { System.currentTimeMillis() / 1000 },
    private val publicKey: String = License.PUBLIC_KEY,
) : EntitlementProvider {
    override fun cachedGrant(): Source? = check()

    override suspend fun grant(): Source? = check()

    /** Verifies [token] and, when it is good, keeps it. Returns what was found either way. */
    fun activate(token: String): License.Result {
        val result = License.verify(token, nowSeconds(), publicKey)
        if (result is License.Result.Valid) store.key = token.trim()
        return result
    }

    private fun check(): Source? {
        val token = store.key ?: return null
        return if (License.verify(token, nowSeconds(), publicKey) is License.Result.Valid) Source.License else null
    }
}
