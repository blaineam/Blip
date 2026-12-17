package com.blainemiller.blip.pro

import org.json.JSONException
import org.json.JSONObject
import java.util.Base64

/**
 * Licences from the shared licensing service: `BLP1.<base64url JSON claims>.<base64url Ed25519
 * signature>`, signed over the ASCII text `BLP1.<payload>` (prefix included). Claims: `v` (1), `id`
 * (the unit of revocation), `p` (the client app, `blip-android` here), `f` (features, `pro` or
 * `all`), `a` (account), `iat`, `exp` (0 = never) and `h` (masked holder, display only). The
 * service mints short licences (14 days) and the app refreshes them; a missed refresh never locks
 * anyone out before `exp` plus a 7-day grace. Verified against the keys pinned in [Endpoints].
 */
object License {
    const val PREFIX = "BLP1"
    const val PRODUCT = "blip"
    const val APP = "blip-android"
    const val GRACE_SECONDS = 7L * 24 * 3600

    data class Claims(
        val id: String,
        val app: String,
        val features: Set<String>,
        val account: String,
        val issuedAt: Long,
        val expires: Long,
        val holder: String?,
    )

    sealed interface Result {
        /** Unlocks. [grace] is true past `exp`, living on the offline grace. */
        data class Valid(val claims: Claims, val grace: Boolean = false) : Result
        data object Malformed : Result
        data object WrongProduct : Result
        data object BadSignature : Result
        data object Expired : Result
        data object Revoked : Result
    }

    /**
     * Checks [token] against [keys] at [nowSeconds], in the format's fixed order: shape, signature,
     * claims, app, revocation, expiry (then grace). Never throws.
     */
    fun verify(
        token: String,
        nowSeconds: Long,
        keys: List<String> = Endpoints.active().keys,
        revoked: Set<String> = emptySet(),
    ): Result {
        val parts = token.trim().split('.')
        if (parts.size != 3) return Result.Malformed
        // A key for another product (ESL1 and so on) is refused before anything else is read.
        if (parts[0] != PREFIX) return Result.WrongProduct
        val signed = "${parts[0]}.${parts[1]}".toByteArray(Charsets.US_ASCII)
        val signature = strictB64(parts[2])?.takeIf { it.size == 64 } ?: return Result.Malformed
        if (!verifiesWithAny(keys, signed, signature)) return Result.BadSignature
        val payload = strictB64(parts[1]) ?: return Result.Malformed
        val claims = try {
            val json = JSONObject(String(payload, Charsets.UTF_8))
            if (json.optInt("v", 0) != 1) return Result.Malformed
            val f = json.optJSONArray("f")
            Claims(
                id = json.getString("id").also { if (it.isEmpty()) return Result.Malformed },
                app = json.getString("p"),
                features = (0 until (f?.length() ?: 0)).map { f!!.getString(it) }.toSet(),
                account = json.getString("a").also { if (it.isEmpty()) return Result.Malformed },
                issuedAt = json.optLong("iat"),
                expires = json.optLong("exp", 0L),
                holder = json.optString("h").takeIf { it.isNotEmpty() },
            )
        } catch (_: JSONException) {
            return Result.Malformed
        }
        if (claims.app != APP || ("pro" !in claims.features && "all" !in claims.features)) return Result.WrongProduct
        if (claims.id in revoked) return Result.Revoked
        if (claims.expires == 0L || nowSeconds < claims.expires) return Result.Valid(claims)
        if (nowSeconds < claims.expires + GRACE_SECONDS) return Result.Valid(claims, grace = true)
        return Result.Expired
    }

    internal fun verifiesWithAny(keys: List<String>, message: ByteArray, signature: ByteArray): Boolean =
        keys.any { k -> strictB64(k)?.takeIf { it.size == 32 }?.let { Ed25519.verify(it, message, signature) } == true }

    /** Strict unpadded base64url: padding, the standard alphabet, whitespace and non-canonical input are refused. */
    internal fun strictB64(s: String): ByteArray? {
        if (s.isEmpty() || s.any { it !in 'A'..'Z' && it !in 'a'..'z' && it !in '0'..'9' && it != '-' && it != '_' }) return null
        return try {
            val b = Base64.getUrlDecoder().decode(s)
            if (Base64.getUrlEncoder().withoutPadding().encodeToString(b) == s) b else null
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}

/** The signed revocation list `BLPR1.<base64url {"iat":int,"ids":[…]}>.<signature>`. */
data class Revocations(val issued: Long, val ids: Set<String>) {
    companion object {
        val EMPTY = Revocations(0, emptySet())
        const val PREFIX = "BLPR1"

        /** Null unless [text] is a validly signed list. */
        fun parse(text: String, keys: List<String>): Revocations? {
            val parts = text.trim().split('.')
            if (parts.size != 3 || parts[0] != PREFIX) return null
            val sig = License.strictB64(parts[2])?.takeIf { it.size == 64 } ?: return null
            if (!License.verifiesWithAny(keys, "${parts[0]}.${parts[1]}".toByteArray(Charsets.US_ASCII), sig)) return null
            val body = License.strictB64(parts[1]) ?: return null
            return try {
                val o = JSONObject(String(body, Charsets.UTF_8))
                val a = o.optJSONArray("ids") ?: return null
                Revocations(o.optLong("iat"), (0 until a.length()).map { a.getString(it) }.toSet())
            } catch (_: JSONException) {
                null
            }
        }

        /** Keeps the newest validly signed list; an equal, older or forged list changes nothing. */
        fun newest(current: Revocations, incoming: Revocations?): Revocations =
            if (incoming != null && incoming.issued > current.issued) incoming else current
    }
}
