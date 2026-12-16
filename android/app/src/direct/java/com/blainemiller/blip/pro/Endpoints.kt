package com.blainemiller.blip.pro

import org.json.JSONObject

/**
 * The licensing service's address and pinned public keys: a copy of the Licensing repo's
 * clients/endpoints.json (one switch for every client). `active` picks the environment and is "live"
 * (the service went live 2026-12-13); only tests parse the test environment. Licences verify offline against these pins, never against what a
 * server says.
 */
object Endpoints {
    const val RAW = """{"_comment": "One switch for every client (Windows, Linux, Android direct, desktop, TS, Kotlin, Swift): read `active`, take that environment's baseUrl and pinned public keys. Flip `active` to \"live\" (or set the app's LICENSING_ENV override) to go live: no code change. `publicKeys` are the Ed25519 public keys (base64url) printed by `npm run keygen` for that environment's signing seed; fill them in when the owner creates each seed. Clients verify licences offline against these pinned keys, never against whatever the server says.", "active": "live", "environments": {"test": {"baseUrl": "https://licensed-test.wemiller.com", "publicKeys": ["TGxAhmjlQ5D795-w0d1RqMVeQQ-PywzZf3SWma90D-k"]}, "live": {"baseUrl": "https://licensed.wemiller.com", "publicKeys": ["z9RNhJ6Qevnl3Zp3mw3nLZ-NJtcx1kmNEAU_s5m2PAQ"]}}, "paths": {"keys": "/v1/keys", "verify": "/v1/verify", "refresh": "/v1/licence/refresh", "revocations": "/v1/revocations/{product}", "linkApple": "/v1/link/apple", "claim": "/v1/claim", "installs": "/v1/installs", "unlink": "/v1/unlink", "plans": "/v1/plans/{product}"}}"""

    data class Endpoint(val name: String, val baseUrl: String, val keys: List<String>)

    fun parse(raw: String = RAW, env: String? = null): Endpoint {
        val root = JSONObject(raw)
        val envs = root.getJSONObject("environments")
        val name = env?.takeIf { envs.has(it) } ?: root.getString("active")
        val e = envs.getJSONObject(name)
        val keys = e.getJSONArray("publicKeys")
        return Endpoint(name, e.getString("baseUrl").trimEnd('/'), (0 until keys.length()).map { keys.getString(it) })
    }

    fun active(): Endpoint = parse()
}
