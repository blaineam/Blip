package com.blainemiller.blip.pro

import android.content.SharedPreferences
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/** The two metered kinds of speed test. Each has its own daily allowance. */
enum class SpeedKind(val id: String) { Internet("internet"), Disk("disk") }

/** Where the counters live: SharedPreferences in the app, a map in tests. */
interface AllowanceStore {
    fun read(key: String): String?
    fun write(key: String, value: String)
}

class PrefsAllowanceStore(private val prefs: SharedPreferences) : AllowanceStore {
    override fun read(key: String): String? = prefs.getString(key, null)
    override fun write(key: String, value: String) {
        prefs.edit().putString(key, value).apply()
    }
}

class MemoryAllowanceStore : AllowanceStore {
    private val map = HashMap<String, String>()
    @Synchronized override fun read(key: String): String? = map[key]
    @Synchronized override fun write(key: String, value: String) {
        map[key] = value
    }
}

/**
 * The free daily speed-test allowance (docs/PRO.md): [FREE_PER_DAY] runs per [SpeedKind] per local
 * calendar day; Blip Pro is unlimited. A run is [consume]d when a manual run starts. The counter
 * is `"<yyyy-MM-dd>|<count>"` per kind, so a new local day starts at zero without any reset job.
 * Like every check in Blip it is honest-by-design: clearing the app's data resets it, and that
 * is accepted (docs/PRO.md "Honest by design").
 */
class SpeedAllowance(
    private val store: AllowanceStore,
    private val isPro: () -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    private val zone: () -> TimeZone = TimeZone::getDefault,
) {
    /** Runs already counted today for [kind]. */
    @Synchronized
    fun used(kind: SpeedKind): Int {
        val parts = store.read(key(kind))?.split('|') ?: return 0
        if (parts.size != 2 || parts[0] != dayKey(now(), zone())) return 0
        return parts[1].toIntOrNull()?.coerceAtLeast(0) ?: 0
    }

    /** Free runs left today; [FREE_PER_DAY] minus used, never below zero. Ignores Pro. */
    fun remaining(kind: SpeedKind): Int = (FREE_PER_DAY - used(kind)).coerceAtLeast(0)

    /** True when a run of [kind] may start now: Pro, or a free run is left. Counts nothing. */
    fun canStart(kind: SpeedKind): Boolean = isPro() || used(kind) < FREE_PER_DAY

    /**
     * Asks to start a run: true (and, for a free user, one run counted) when it may start, false
     * when today's free runs are spent. Pro is always true and counts nothing.
     */
    @Synchronized
    fun consume(kind: SpeedKind): Boolean {
        if (isPro()) return true
        val used = used(kind)
        if (used >= FREE_PER_DAY) return false
        store.write(key(kind), dayKey(now(), zone()) + "|" + (used + 1))
        return true
    }

    private fun key(kind: SpeedKind) = "allowance.${kind.id}"

    companion object {
        const val FREE_PER_DAY = 2

        /** The local calendar day of [ms] in [zone], as `yyyy-MM-dd`. */
        fun dayKey(ms: Long, zone: TimeZone): String {
            val c = Calendar.getInstance(zone).apply { timeInMillis = ms }
            return String.format(Locale.US, "%04d-%02d-%02d", c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
        }
    }
}
