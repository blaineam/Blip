package com.blainemiller.blip.pro

/**
 * The paid features, one id per row of the table in docs/PRO.md (owner decision, 2026-12-10: free
 * is the basic monitor, everything else is Blip Pro, no grandfathering). Every gate asks
 * [Entitlement.allows] with one of these, so moving a feature between free and paid is a one-line
 * change here.
 *
 * "Locked" below is the direct build. The Google Play edition shows none of these features at all
 * ([offersPro], [Pro.showsLocked]); only the daily speed-test limit can stop someone there, with one
 * plain line.
 *
 * Audit of the Android app, feature by feature ([onAndroid] says whether the app has it at all):
 *  - [SpeedTests]: the internet speed test (Speed tab, Settings server, the in-browser public
 *    test) and the disk speed test (Storage detail). Free is [SpeedAllowance.FREE_PER_DAY] runs a
 *    day per kind; consumed when a manual run starts (`SpeedScreen`, `StorageDetail`).
 *  - [CableSpeedTest]: the Line tab (iperf3 line test) and its share card and report. The tab stays
 *    visible; locked it shows the Pro badge and a button to the Pro sheet (`MainActivity`).
 *  - [Traceroute]: the Traceroute mode of the Network tab (start, hops) and the DB-IP Lite
 *    hop-location database download (Network tab, Settings). Android has no map. Ping stays free.
 *  - [ExternalDisks]: the SD card / USB volume targets of the disk speed test (`StorageDetail`).
 *    Android lists no external volumes anywhere else; the internal storage figures stay free.
 *  - [HistoryExport]: "Share snapshot" (the Markdown snapshot file) from the Overview toolbar and
 *    the launcher shortcut. Android keeps no full history beyond the last results, so there is
 *    nothing else to export; the Line share card and report belong to [CableSpeedTest].
 *  - [Automation]: the launcher shortcuts (long-press the icon: run benchmark, run speed test,
 *    share snapshot), the Android counterpart of the iOS Shortcuts actions. Locked, a shortcut
 *    opens its tab, runs nothing and shows the Pro sheet. The widgets only display the last
 *    result and open the app, so they are free.
 *  - NOT ON ANDROID, so nothing is gated: [ScheduledTests] (no scheduler), [KeepAwake] (the only
 *    keep-screen-on is the bench's own window flag while it runs, not a user feature), [DriveHealth]
 *    (no SMART or NVMe data is readable without privileges), [CustomColors] (the theme follows the
 *    system; there is no colour setting), [ProcessControl] (Android has no process list).
 */
enum class Feature(val id: String, val onAndroid: Boolean) {
    SpeedTests("speedTests", true),
    ScheduledTests("scheduledTests", false),
    CableSpeedTest("cableSpeedTest", true),
    Traceroute("traceroute", true),
    KeepAwake("keepAwake", false),
    DriveHealth("driveHealth", false),
    ExternalDisks("externalDisks", true),
    CustomColors("customColors", false),
    HistoryExport("historyExport", true),
    Automation("automation", true),
    ProcessControl("processControl", false),
    ;

    companion object {
        /** The features this build can actually gate, in the order the Pro sheet lists them. */
        val gatedOnAndroid: List<Feature> = entries.filter { it.onAndroid }
    }
}

/**
 * What stays free, as ids (docs/PRO.md "Free"). Nothing here is ever checked against an
 * [Entitlement]; the list exists so a test can fail if a free capability is also named as a
 * [Feature].
 */
object FreeFeatures {
    val ids: List<String> = listOf(
        "monitors", // CPU, memory, storage figures, network, battery, thermal, device detail
        "bench",
        "ping",
        "widgets", // display only
        "recentResults",
        "firstSpeedTestsEachDay", // SpeedAllowance.FREE_PER_DAY per kind; more is Feature.SpeedTests
    )
}
