package com.blainemiller.blip

import com.blainemiller.blip.pro.Entitlement
import com.blainemiller.blip.pro.EntitlementProvider
import com.blainemiller.blip.pro.Pro
import com.blainemiller.blip.pro.Source

/** A provider with a fixed answer, for tests that need Blip Pro on or off. */
class FixedProvider(private val answer: Source?) : EntitlementProvider {
    override suspend fun grant() = answer
    override fun cachedGrant() = answer
}

object ProTest {
    /** Blip Pro held (as if by the Miller Suite). Keeps the app's real allowance counters. */
    fun unlock() = Pro.install(Entitlement(listOf(FixedProvider(Source.Suite))))

    /** The free app: no provider grants. */
    fun lock() = Pro.install(Entitlement(listOf(FixedProvider(null))))
}
