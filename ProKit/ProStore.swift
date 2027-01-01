//
//  ProStore.swift
//  Blip
//
//  The observable side of Blip Pro. Providers answer "does this device hold Pro, and
//  why"; the store merges them, caches the answer so Blip starts unlocked offline, and
//  drives purchase and restore.
//
//  App Store builds (Mac + iPhone/iPad, one universal-purchase product) use StoreKit 2.
//  The direct Mac download and Homebrew cask are the free app: no purchase, no key.
//  Apple builds never accept license keys (guideline 3.1.1). The Miller Suite provider
//  (ProSuite.swift) is one more union member: Pro is free for Suite and Ultimate subscribers.
//

import Foundation
import SwiftUI
#if APPSTORE || os(iOS)
import StoreKit
#endif

#if APPSTORE || os(iOS)
/// StoreKit facts, behind a protocol so tests can drive the store.
protocol ProStoreFacts: Sendable {
    func hasVerifiedPurchase() async -> Bool
    func displayPrice() async -> String?
    func purchase() async throws -> SuitePurchaseOutcome
    func sync() async
}

struct StoreKitFacts: ProStoreFacts {
    func hasVerifiedPurchase() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.productID == ProAccess.productID, tx.revocationDate == nil { return true }
        }
        return false
    }
    func displayPrice() async -> String? {
        try? await Product.products(for: [ProAccess.productID]).first?.displayPrice
    }
    func purchase() async throws -> SuitePurchaseOutcome {
        guard let product = try await Product.products(for: [ProAccess.productID]).first else { return .unavailable }
        switch try await product.purchase() {
        case .success(.verified(let tx)):
            await tx.finish()
            return .purchased
        case .success(.unverified): return .unverified
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }
    func sync() async { try? await AppStore.sync() }
}

/// The signed record of how this Apple Account first got Blip.
struct StoreKitOriginalPurchaseFacts: ProOriginalPurchaseFacts {
    func originalPurchase() async -> OriginalPurchase? {
        guard case .verified(let tx)? = try? await AppTransaction.shared else { return nil }
        return OriginalPurchase(date: tx.originalPurchaseDate, isProduction: tx.environment == .production)
    }
}

struct StorePurchaseProvider: ProProvider {
    let facts: ProStoreFacts
    func grant() async -> ProSource? { await facts.hasVerifiedPurchase() ? .store : nil }
}

#endif

/// UserDefaults is documented thread-safe but not yet marked Sendable.
struct DefaultsBox: @unchecked Sendable { let value: UserDefaults; init(_ v: UserDefaults) { value = v } }

@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()

    @Published private(set) var source: ProSource?
    /// The providers have answered in this launch; before that, `source` is only the cached answer.
    @Published private(set) var isResolved = false
    @Published private(set) var price: String?
    @Published private(set) var isWorking = false
    @Published var message: String?

    var isPro: Bool { source != nil }
    func allows(_ feature: ProFeature) -> Bool {
        #if DEBUG
        if ProHermetic.isUnlocked { return true }
        #endif
        return ProEntitlement.allows(feature, source: source)
    }

    /// True where the App Store can sell it.
    let canBuyInApp: Bool
    /// The Mac direct build: free features only, Pro lives in the App Store version.
    var isFreeOnlyBuild: Bool { ProBuild.isFreeOnlyBuild }

    private var providers: [ProProvider]
    /// Refreshes numbered in the order they were asked for, and the newest one applied.
    private var started = 0
    private var applied = 0
    private let defaults: UserDefaults
    /// The stored licence key and revocation list (the Mac direct and Homebrew builds only use them).
    let licenceStore: ProLicenceStore
    /// The licensing service calls; tests replace it so nothing touches the network.
    var licenceNetwork: ProLicenceNetwork = LiveProLicenceNetwork()
    #if APPSTORE || os(iOS)
    private let facts: ProStoreFacts?
    #endif
    private var updates: Task<Void, Never>?
    /// When Blip last looked because it came forward.
    private var returned: Date?
    static let returnInterval: TimeInterval = 60

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.licenceStore = ProLicenceStore(defaults: defaults)
        self.source = ProCache.source(defaults)
        #if APPSTORE || os(iOS)
        let facts = StoreKitFacts()
        self.facts = facts
        self.canBuyInApp = true
        self.providers = [StorePurchaseProvider(facts: facts)]
        // Bought Blip when it was a paid app: Pro for life.
        self.providers.append(EarlierBuyerProvider(facts: StoreKitOriginalPurchaseFacts(), defaults: DefaultsBox(defaults)))
        // A Suite or Ultimate plan bought in Blip itself (SuitePlans.swift).
        self.providers.append(SuitePurchaseProvider(facts: StoreKitSuitePlanFacts()))
        #if canImport(MillerSuite)
        // Free for Miller Suite and Ultimate subscribers. A union with the own purchase: never subtracts.
        self.providers.append(SuiteProvider(facts: MillerSuiteFacts()))
        #endif
        #else
        self.canBuyInApp = false
        // The Mac direct download and Homebrew cask sell nothing. A Miller Suite or Ultimate subscriber
        // holds a signed licence key from the licensing service (ProLicence.swift).
        self.providers = [LicenceProvider(store: licenceStore)]
        #endif
    }

    #if APPSTORE || os(iOS)
    /// Tests: a store with fake StoreKit facts.
    init(defaults: UserDefaults, facts: ProStoreFacts, suite: ProSuiteFacts? = nil, plans: SuiteStoreFacts? = nil,
         original: ProOriginalPurchaseFacts? = nil) {
        self.defaults = defaults
        self.licenceStore = ProLicenceStore(defaults: defaults)
        self.facts = facts
        self.canBuyInApp = true
        self.source = ProCache.source(defaults)
        self.providers = [StorePurchaseProvider(facts: facts)] + (suite.map { [SuiteProvider(facts: $0)] } ?? [])
            + (plans.map { [SuitePurchaseProvider(facts: $0)] } ?? [])
            + (original.map { [EarlierBuyerProvider(facts: $0, defaults: DefaultsBox(defaults))] } ?? [])
    }
    #endif

    #if DEBUG
    /// Screenshot rendering only (BlipTests/ProShotRenderTests): StoreKit cannot load the product
    /// in the QA guest, so the display price is supplied at run time and never kept in a file.
    func setDisplayPriceForScreenshot(_ value: String?) { price = value }

    /// Unit tests: put the shared store in a given entitlement state (and its cache with it), so
    /// the unlocked views can be hosted. Callers restore the previous source.
    func setSourceForTesting(_ value: ProSource?, resolved: Bool = true) {
        started += 1
        applied = started
        set(value)
        isResolved = resolved
    }
    #endif

    /// Tests and the future Suite entitlement.
    func register(_ provider: ProProvider) { providers.append(provider) }

    func start() {
        #if APPSTORE || os(iOS)
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let tx) = result { await tx.finish() }
                    await self?.refresh()
                }
            }
        }
        #endif
        Task {
            // The Mac direct and Homebrew builds: now, and again every six hours while Blip runs.
            while isFreeOnlyBuild {
                await ProLicenceSync.run(store: licenceStore, network: licenceNetwork)
                await refresh()
                do { try await Task.sleep(for: ProLicenceConfig.syncEvery) } catch { return }
            }
            await refresh()
        }
    }

    /// The Mac direct and Homebrew builds: a licence key from the licensing service (Miller Suite or Ultimate).
    /// Checked offline against the pinned keys before it is kept; a bad key changes nothing.
    func activateLicence(_ text: String) async {
        guard isFreeOnlyBuild else { return }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch ProLicenceVerifier().verify(key, now: Int64(Date().timeIntervalSince1970), revoked: licenceStore.revoked.ids) {
        case .active, .grace:
            licenceStore.token = key
            message = nil
            await refresh()
        case .invalid:
            message = String(localized: "That license key was not accepted. Check that you copied all of it.")
        }
    }

    func removeLicence() async {
        licenceStore.token = nil
        await refresh()
    }

    /// A plan bought in another of the apps, or on another device, arrives through the shared
    /// keychain group or iCloud, and no StoreKit update announces it. So Blip looks again when it
    /// comes forward, at most once a minute.
    func refreshOnReturn(now: Date = Date()) async {
        if let returned, (0..<Self.returnInterval).contains(now.timeIntervalSince(returned)) { return }
        returned = now
        await refresh()
    }

    func refresh() async {
        #if DEBUG
        // The hermetic UI-test modes have no App Store and seeded preferences: they run either
        // fully unlocked or as the plain free app (-BlipUITestFree 1), never by the providers.
        if UITestMode.isActive { set(ProHermetic.isUnlocked ? .store : nil); isResolved = true; return }
        #endif
        started += 1
        let mine = started
        var grants: [ProSource?] = []
        for p in providers { grants.append(await p.grant()) }
        // Providers can be slow. An answer asked for before one already applied is out of date:
        // applying it could relock a purchase made in the meantime.
        if mine > applied {
            applied = mine
            set(ProEntitlement.merge(grants))
        }
        isResolved = true
        await loadPrice()
    }

    /// Blip Pro's price from the App Store, asked for until it answers.
    func loadPrice() async {
        #if APPSTORE || os(iOS)
        if price == nil { price = await facts?.displayPrice() }
        #endif
    }

    #if APPSTORE || os(iOS)
    /// Buys Blip Pro. Anything but a purchase or a cancel leaves a `message`; nil means it
    /// failed with an error, which is the message.
    @discardableResult
    func buy() async -> SuitePurchaseOutcome? {
        guard let facts else { return nil }
        isWorking = true
        defer { isWorking = false }
        message = nil
        do {
            let outcome = try await facts.purchase()
            if outcome == .purchased { await refresh() }
            message = outcome.message
            return outcome
        } catch {
            message = error.localizedDescription
            return nil
        }
    }
    #endif

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        #if APPSTORE || os(iOS)
        await facts?.sync()
        #endif
        await refresh()
        if !isPro { message = String(localized: "No earlier purchase was found for this Apple Account.") }
    }

    private func set(_ value: ProSource?) {
        source = value
        ProCache.write(value, defaults: defaults)
    }
}
