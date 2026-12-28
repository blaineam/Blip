package com.blainemiller.blip.pro

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue

/** Test tags for the gate surfaces (`ProSurfaces.kt`, one per edition). */
object ProGateTags {
    const val LOCKED = "proLocked"
    const val SPEED_LIMIT = "proSpeedLimit"
}

/** True when [feature] is unlocked; recomposes when a purchase, restore or key changes that. */
@Composable
fun allowsPro(feature: Feature): Boolean {
    val source by Pro.entitlement.source.collectAsState()
    return source != null && Pro.allows(feature)
}

/**
 * True when [feature]'s control belongs on screen: it works, or this edition shows it locked. In the
 * Google Play edition a feature that doesn't work is not on screen at all.
 */
@Composable
fun offersPro(feature: Feature): Boolean = allowsPro(feature) || Pro.showsLocked
