package com.blainemiller.blip.pro

/** What entering a licence key found. */
enum class Activation { Accepted, Expired, Revoked, Invalid }

/** The next step of a purchase through the licensing service. */
sealed interface PurchaseStep {
    /** Open this checkout page in the browser. */
    data class Open(val url: String) : PurchaseStep
    /** An earlier purchase turned out to be paid and was picked up: nothing to open. */
    data object AlreadyPaid : PurchaseStep
    data class Failed(val message: String) : PurchaseStep
}

/** What claiming a paid checkout found. */
sealed interface ClaimStep {
    data object Accepted : ClaimStep
    /** The payment isn't confirmed yet; ask again shortly. */
    data object Pending : ClaimStep
    data class Failed(val message: String) : ClaimStep
}

/**
 * The direct build's way to Blip Pro: a licence from the shared licensing service. The Google Play
 * build has none of this: [createLicensing] is a stub there that returns null, and the direct
 * implementation is not compiled into it (src/direct vs src/play), so the Play app has no unlock,
 * purchase or key path of any kind and no Google Play Billing.
 */
interface Licensing : EntitlementProvider {
    fun activate(token: String): Activation

    /** Starts the one-time purchase (network). The price is shown on the checkout page, not here. */
    suspend fun startPurchase(): PurchaseStep

    /** True after [startPurchase] opened a checkout that has not been claimed yet, in this run or an earlier one. */
    val canClaim: Boolean

    /** Claims the purchases started here, or just the one whose id is given. */
    suspend fun claimPurchase(session: String? = null): ClaimStep

    /**
     * Claims a purchase paid meanwhile, takes the newest revocation list, then refreshes the stored licence when it
     * is near expiry or past it. Silent. Without a licence or a purchase it calls nothing.
     */
    suspend fun sync()
}
