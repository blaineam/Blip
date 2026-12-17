package com.blainemiller.blip.pro

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * The union of the providers: [allows] is true when any one of them grants Pro. The answer is a
 * [StateFlow] so the UI follows a purchase, a restore or a pasted key as it happens.
 */
class Entitlement(private val providers: List<EntitlementProvider>) {
    private val _source = MutableStateFlow(providers.firstNotNullOfOrNull { it.cachedGrant() })

    /** Why Pro is held right now; null when it isn't. */
    val source: StateFlow<Source?> = _source

    fun allows(@Suppress("UNUSED_PARAMETER") feature: Feature): Boolean = _source.value != null

    /** Asks every provider again and publishes the first grant (providers are in priority order). */
    suspend fun refresh(): Source? {
        val answer = providers.firstNotNullOfOrNull { provider ->
            try {
                provider.grant()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                // A provider that fails (billing unreachable) grants nothing; the others still count.
                null
            }
        }
        _source.value = answer
        return answer
    }
}
