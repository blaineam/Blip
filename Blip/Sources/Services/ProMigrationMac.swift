//
//  ProMigrationMac.swift
//  Blip
//
//  Someone who had Blip before Pro existed may have a feature switched on that is now Pro
//  (a scheduled test, a monochrome or custom menu-bar colour, an external drive chosen for
//  disk tests, Keep Awake's lid and mouse options). Unless they bought Blip while it was
//  paid (they hold Pro already), Blip tells them once and offers two buttons, "Unlock" or "Turn Off Pro Features". This type is the
//  detection and the turn-off, with the preferences store injected so it is unit-tested
//  against scratch defaults. The window that hosts `ProMigrationView` lives in BlipApp.
//

import Foundation

struct ProMigrationMac {
    let defaults: UserDefaults

    /// Preference keys that make a Pro feature "in use". The detail panels and SettingsView own them.
    enum Keys {
        static let netAutoRun = "netSpeedAutoRun"
        static let diskAutoRun = "diskSpeedAutoRun"
        static let colorOverride = "accentColorOverride"
        /// The saved external-drive target of the disk speed test (a plain or security-scoped bookmark).
        static let externalBookmark = "diskSpeedTestBookmark"
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// What is configured or running that now needs Blip Pro, in the order the sheet lists it.
    /// An installed location database is not a use: nothing runs. `keepAwakeActive` is the live
    /// state, since an active Keep Awake is not persisted.
    func inUse(keepAwakeActive: Bool = false) -> [ProFeature] {
        var used: [ProFeature] = []
        if defaults.bool(forKey: Keys.netAutoRun) || defaults.bool(forKey: Keys.diskAutoRun) {
            used.append(.scheduledTests)
        }
        if !(defaults.string(forKey: Keys.colorOverride) ?? "").isEmpty {
            used.append(.customColors)
        }
        if defaults.data(forKey: Keys.externalBookmark) != nil {
            used.append(.externalDisks)
        }
        if keepAwakeActive || defaults.bool(forKey: KeepAwake.Keys.lidClosed) || defaults.bool(forKey: KeepAwake.Keys.jiggle) {
            used.append(.keepAwake)
        }
        return used
    }

    var isHandled: Bool { defaults.bool(forKey: ProMigration.dismissedKey) }

    /// The features to list when the one-time sheet should appear, else nil.
    func promptFeatures(isPro: Bool, keepAwakeActive: Bool = false) -> [ProFeature]? {
        let used = inUse(keepAwakeActive: keepAwakeActive)
        return ProMigration.shouldPrompt(isPro: isPro, inUse: used, handled: isHandled) ? used : nil
    }

    /// "Turn Off Pro Features": switches off exactly the listed features in the preferences and
    /// records that the sheet is handled. The caller also stops the live objects (interval timers,
    /// Keep Awake), which read these same preferences.
    func turnOff(_ features: [ProFeature]) {
        for feature in features {
            switch feature {
            case .scheduledTests:
                defaults.set(false, forKey: Keys.netAutoRun)
                defaults.set(false, forKey: Keys.diskAutoRun)
            case .customColors:
                // The colour mode is derived from this value (empty = category colours).
                defaults.set("", forKey: Keys.colorOverride)
            case .externalDisks:
                defaults.removeObject(forKey: Keys.externalBookmark)
            case .keepAwake:
                defaults.set(false, forKey: KeepAwake.Keys.lidClosed)
                defaults.set(false, forKey: KeepAwake.Keys.jiggle)
            default:
                break
            }
        }
        markHandled()
    }

    func markHandled() { defaults.set(true, forKey: ProMigration.dismissedKey) }
}
