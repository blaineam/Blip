//
//  BlipPro.swift
//  Blip
//
//  Blip Pro: one optional, one-time purchase for power-user extras. The base app
//  (every monitor, the speed tests, the Cable Speed Test, drive health, Keep Awake)
//  is free and stays free. See docs/PRO.md for the split and the reasoning.
//
//  This file is the pure part: the feature table, the free daily allowance and how
//  entitlement sources combine. It has no UI and no StoreKit,
//  so it is unit-tested directly and a Miller Suite entitlement can plug in as one
//  more `ProProvider` without touching any gate.
//
//  Blip is open source. The checks are honest by design: no obfuscation, no server
//  round trips, no anti-tamper. They are the supported way to pay for the official build.
//

import Foundation

// MARK: - Features

/// Everything Blip Pro unlocks. The free app is the basic monitor; everything else is here.
/// Owner decision 2026-12-10 (docs/PRO.md): moving a feature between free and paid is one line.
enum ProFeature: String, CaseIterable, Sendable {
    /// More than `SpeedAllowance.freePerDay` runs of a speed test a day.
    case speedTests
    /// Auto-run speed and disk tests on an interval.
    case scheduledTests
    /// The Cable Speed Test (iperf3 line test) and its share card.
    case cableSpeedTest
    /// Live traceroute/MTR, the hop map and the location database.
    case traceroute
    /// Keep Awake in full.
    case keepAwake
    /// Drive health (SMART / NVMe health log).
    case driveHealth
    /// External volumes (free is the internal disk only).
    case externalDisks
    /// Monochrome and custom menu-bar colours (free is category colours).
    case customColors
    /// Saved full history and export.
    case historyExport
    /// Every Shortcuts / App Intents action.
    case automation
    /// Ending a process from the list.
    case processControl

    static let paid: Set<ProFeature> = Set(ProFeature.allCases)

    var isPaid: Bool { Self.paid.contains(self) }
}

/// Why a device holds Blip Pro. Nobody who got Blip for free gets Pro for free; anyone who paid for it keeps it.
enum ProSource: String, Sendable, Equatable {
    case store
    /// Bought Blip on the App Store while it was a paid app (EarlierBuyer).
    case earlierBuyer
    /// A signed licence key from the licensing service (the Mac direct and Homebrew builds only).
    case license
    case suite
}

// MARK: - Providers

/// Something that can say whether this device holds Blip Pro, and why.
/// The Miller Suite adds itself by implementing this and registering with `ProStore`.
protocol ProProvider: Sendable {
    func grant() async -> ProSource?
}

enum ProEntitlement {
    /// The strongest reason wins when several providers grant.
    static let priority: [ProSource] = [.store, .earlierBuyer, .license, .suite]

    static func merge(_ grants: [ProSource?]) -> ProSource? {
        let present = Set(grants.compactMap { $0 })
        return priority.first(where: present.contains)
    }

    static func allows(_ feature: ProFeature, source: ProSource?) -> Bool {
        feature.isPaid ? source != nil : true
    }
}

// MARK: - Earlier buyers

/// What the App Store's signed app transaction says about how this person first got Blip.
struct OriginalPurchase: Sendable, Equatable {
    /// `AppTransaction.originalPurchaseDate`.
    let date: Date
    /// False for TestFlight, App Review (sandbox) and Xcode, whose original purchase is a placeholder.
    let isProduction: Bool
}

/// Anyone who ever paid for Blip has Blip Pro for life: the people who bought it on the Mac App Store
/// before it became a free app.
///
/// The rule goes by the date of the first purchase, not `originalAppVersion`: version 1.8.0 was on
/// sale both before and after the app became free, so no version number separates the two, and the
/// version's format differs between macOS and iOS.
enum EarlierBuyer {
    /// 2026-08-22 00:00 UTC, when Blip became free. A first purchase before this was a paid one.
    static let freeSince = Date(timeIntervalSince1970: 1_787_356_800)
    static let cacheKey = "blip.pro.earlierBuyer"

    static func qualifies(_ purchase: OriginalPurchase) -> Bool {
        purchase.isProduction && purchase.date < freeSince
    }
}

/// Behind a protocol so tests drive the provider without StoreKit.
protocol ProOriginalPurchaseFacts: Sendable {
    /// nil when the App Store gave no verified answer.
    func originalPurchase() async -> OriginalPurchase?
}

struct EarlierBuyerProvider: ProProvider {
    let facts: ProOriginalPurchaseFacts
    let defaults: DefaultsBox

    /// A verified production answer is remembered, so a later launch where the App Store does not
    /// answer keeps Pro. A sandbox answer (TestFlight over the same preferences) grants nothing and
    /// leaves that memory alone.
    func grant() async -> ProSource? {
        guard let purchase = await facts.originalPurchase() else {
            return defaults.value.bool(forKey: EarlierBuyer.cacheKey) ? .earlierBuyer : nil
        }
        let qualifies = EarlierBuyer.qualifies(purchase)
        if purchase.isProduction { defaults.value.set(qualifies, forKey: EarlierBuyer.cacheKey) }
        return qualifies ? .earlierBuyer : nil
    }
}

enum ProBuild {
    /// The Mac direct download and Homebrew cask sell nothing: Pro is sold in the App Store version. A Miller Suite or
    /// Ultimate subscriber can still paste a license key from the licensing service (ProLicence.swift); the Apple builds
    /// never take license keys (guideline 3.1.1).
    #if os(macOS) && !APPSTORE
    static let isFreeOnlyBuild = true
    #else
    static let isFreeOnlyBuild = false
    #endif

    /// Where the free-only build sends people who want Pro.
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6762329495")!
}

enum ProAccess {
    /// App Store product id of the one-time unlock (non-consumable, universal purchase:
    /// the same product covers the Mac and iPhone/iPad app).
    static let productID = "com.blainemiller.Blip.pro"

    static let showSheetNotification = Notification.Name("BLIP.showProSheet")
}

// MARK: - Free daily allowance for speed tests

/// The free app may run each speed test twice a day. Counted per local calendar day and per
/// kind, on the device. Honest by design: it lives in plain preferences.
enum SpeedAllowance {
    static let freePerDay = 2

    enum Kind: String, CaseIterable, Sendable {
        case internet, disk
    }

    private static func key(_ kind: Kind) -> String { "blip.pro.allowance.\(kind.rawValue)" }

    private static func today(_ now: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func used(_ kind: Kind, defaults: UserDefaults = .standard, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let parts = (defaults.string(forKey: key(kind)) ?? "").split(separator: "|")
        guard parts.count == 2, String(parts[0]) == today(now, calendar), let n = Int(parts[1]) else { return 0 }
        return n
    }

    /// nil means unlimited (Pro).
    static func remaining(_ kind: Kind, isPro: Bool, defaults: UserDefaults = .standard, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        isPro ? nil : max(0, freePerDay - used(kind, defaults: defaults, now: now, calendar: calendar))
    }

    static func canRun(_ kind: Kind, isPro: Bool, defaults: UserDefaults = .standard, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        isPro || used(kind, defaults: defaults, now: now, calendar: calendar) < freePerDay
    }

    /// Records one run. Call when a run starts; returns false (and records nothing) when the
    /// free allowance is spent.
    @discardableResult
    static func consume(_ kind: Kind, isPro: Bool, defaults: UserDefaults = .standard, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard canRun(kind, isPro: isPro, defaults: defaults, now: now, calendar: calendar) else { return false }
        if !isPro {
            defaults.set("\(today(now, calendar))|\(used(kind, defaults: defaults, now: now, calendar: calendar) + 1)", forKey: key(kind))
        }
        return true
    }

    /// Convenience for UI code: the cached entitlement decides.
    static func canRunNow(_ kind: Kind) -> Bool {
        canRun(kind, isPro: ProCache.allows(.speedTests))
    }

    @discardableResult
    static func consumeNow(_ kind: Kind) -> Bool {
        consume(kind, isPro: ProCache.allows(.speedTests))
    }
}

// MARK: - Someone is using a feature that is now Pro

/// What the person was using before Pro existed. Each app supplies its own detection and its
/// own "turn it off"; the decision of whether to ask is shared.
enum ProMigration {
    static let dismissedKey = "blip.pro.migrationHandled"

    /// Ask when they do not hold Pro, are using something locked, and have not handled it.
    static func shouldPrompt(isPro: Bool, inUse: [ProFeature], handled: Bool) -> Bool {
        !isPro && !inUse.isEmpty && !handled
    }
}

// MARK: - Concrete providers

/// A fixed answer, for tests and for the day the Suite provider is added.
struct StaticProvider: ProProvider {
    let source: ProSource?
    func grant() async -> ProSource? { source }
}

/// Thread-safe cache of the last verified answer, read by Shortcuts and background code
/// that cannot await the store. The store refreshes it on every launch.
enum ProCache {
    static let key = "blip.pro.cached"
    static let sourceKey = "blip.pro.cachedSource"

    static func source(_ defaults: UserDefaults = .standard) -> ProSource? {
        guard defaults.bool(forKey: key) else { return nil }
        return ProSource(rawValue: defaults.string(forKey: sourceKey) ?? "") ?? .store
    }

    static func allows(_ feature: ProFeature, defaults: UserDefaults = .standard) -> Bool {
        #if DEBUG
        if ProHermetic.isUnlocked { return true }
        #endif
        return ProEntitlement.allows(feature, source: source(defaults))
    }

    static func write(_ source: ProSource?, defaults: UserDefaults = .standard) {
        defaults.set(source != nil, forKey: key)
        defaults.set(source?.rawValue, forKey: sourceKey)
    }
}

#if DEBUG
/// The hermetic UI-test and screenshot modes have no App Store, so they run unlocked
/// unless a test passes `-BlipUITestFree 1` to see the free app.
enum ProHermetic {
    static var isUnlocked: Bool {
        guard UITestMode.isActive else { return false }
        return UITestMode.value("BlipUITestFree") != "1"
    }
}
#endif
