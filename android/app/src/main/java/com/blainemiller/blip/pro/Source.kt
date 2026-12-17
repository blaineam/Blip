package com.blainemiller.blip.pro

/** Why a device holds Blip Pro. [None] is "it doesn't". There is no grandfathering (docs/PRO.md). */
enum class Source { None, Store, License, Suite }

/**
 * Something that answers "does this device hold Blip Pro, and from which source?". Null is "no
 * grant from me". The Miller Suite reaches Android through the licensing service (it grants the same BLP1 licence); a direct provider would be one more implementation, registered in
 * [Pro.providersFor]; no gate changes.
 */
interface EntitlementProvider {
    /** A fresh answer. May be slow (a billing round-trip). */
    suspend fun grant(): Source?

    /** The last answer that needs no waiting, for the first frame; null if there isn't one. */
    fun cachedGrant(): Source? = null
}
