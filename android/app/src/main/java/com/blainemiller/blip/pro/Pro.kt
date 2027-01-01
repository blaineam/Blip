package com.blainemiller.blip.pro

import android.content.Context
import android.os.SystemClock
import com.blainemiller.blip.BuildConfig
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/**
 * The app's one Blip Pro state: the providers, their union ([entitlement]) and whether the Pro
 * sheet is showing. [init] runs once from `BlipApplication`.
 *
 * Providers, in priority order:
 *  1. [Licensing] (direct build: the shared licensing service). The Play build is free-only: no providers at all, and
 *     no Google Play Billing anywhere.
 *  Miller Suite and Ultimate subscribers get Pro free through the same licensing service: it mints the app's own
 *  BLP1 licence for them (catalog `includes`), so no separate provider is needed and nothing here changes.
 *
 * There is no grandfathering (docs/PRO.md): someone who had Blip before Pro is owed nothing.
 *
 * Migration decision (replaces grandfathering): Android persists no Pro-feature configuration.
 * The only Pro-adjacent thing on disk is the DB-IP hop-location database, which is data a person
 * downloaded, not a running or configured feature, so it is not "usage": no "these features are
 * part of Blip Pro" prompt is shown on Android, and an installed database stays on disk and can
 * still be removed in Settings (the traceroute that uses it is what is locked).
 *
 * The free daily speed-test allowance is [allowance]; it follows [allows] for Pro.
 */
object Pro {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    @Volatile
    private var current: Entitlement = Entitlement(emptyList())

    /** The current entitlement. Replaced only by [init] / [install]. */
    val entitlement: Entitlement get() = current

    /** The licence-key path, or null in the free-only Play build. */
    @Volatile
    var license: Licensing? = null
        private set

    /** The free daily speed-test allowance. Counters live in the `blip.pro` preferences. */
    @Volatile
    var allowance: SpeedAllowance = SpeedAllowance(MemoryAllowanceStore(), { allows(Feature.SpeedTests) })
        private set

    private val _sheet = MutableStateFlow(false)

    /**
     * True when this edition shows a feature it has locked, with the way to unlock it. The Google Play
     * edition has no way to unlock anything, so it leaves such features out and never opens the sheet.
     */
    val showsLocked: Boolean = !BuildConfig.FREE_ONLY

    /** True while the Pro sheet is open. */
    val sheet: StateFlow<Boolean> = _sheet

    fun init(context: Context) {
        val app = context.applicationContext
        val prefs = app.getSharedPreferences("blip.pro", Context.MODE_PRIVATE)
        val licence = if (BuildConfig.FREE_ONLY) null else createLicensing(prefs)
        install(
            Entitlement(listOfNotNull(licence)), licence,
            SpeedAllowance(PrefsAllowanceStore(prefs), { allows(Feature.SpeedTests) }),
        )
        refresh()
        sync()
    }

    private const val SYNC_EVERY_MS = 6L * 3600 * 1000
    private const val CLAIM_AGAIN_MS = 15_000L

    @Volatile
    private var lastSync = 0L

    private fun sync() {
        val l = license ?: return
        lastSync = SystemClock.elapsedRealtime()
        scope.launch { l.sync(); current.refresh() }
    }

    /**
     * Blip is on screen again: picks up a purchase paid in the browser, and otherwise repeats the background pass
     * when the last one was six hours ago.
     */
    fun resumed() {
        val l = license ?: return
        val wait = if (l.canClaim && current.source.value == null) CLAIM_AGAIN_MS else SYNC_EVERY_MS
        if (SystemClock.elapsedRealtime() - lastSync >= wait) sync()
    }

    /** Sets what [entitlement] is. [init] uses it; tests call it with fakes. */
    fun install(
        entitlement: Entitlement,
        license: Licensing? = null,
        allowance: SpeedAllowance? = null,
    ) {
        current = entitlement
        this.license = license
        if (allowance != null) this.allowance = allowance
    }

    /** Asks every provider again, off the main thread. */
    fun refresh() {
        scope.launch { current.refresh() }
    }

    fun allows(feature: Feature): Boolean = current.allows(feature)

    fun showSheet() {
        if (showsLocked) _sheet.value = true
    }

    fun hideSheet() {
        _sheet.value = false
    }
}
