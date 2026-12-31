import Foundation
import Observation

public enum SuiteShowcaseOutcome: Equatable, Sendable { case bought, pending, cancelled, failed }

/// What the showcase needs from an app's store. The screen only reads offers and passes taps on; buying, verifying and unlocking stay in the store.
@MainActor
public protocol SuiteShowcaseStore: AnyObject, Observable, Sendable {
    /// Only what the App Store returned. Leave out a product without a price instead of guessing one.
    var offers: [SuiteShowcaseOffer] { get }
    var busy: Bool { get }
    /// A sentence for the person, already in their language, or nil.
    var message: String? { get }
    /// Fetches the products and reads again what is owned.
    func load() async
    func buy(_ id: String) async -> SuiteShowcaseOutcome
    func restore() async
}

/// An app's own purchases beside the shared bundles.
@MainActor @Observable
public final class SuiteCombinedShowcaseStore: SuiteShowcaseStore {
    private let own: any SuiteShowcaseStore
    private let bundles: any SuiteShowcaseStore
    public init(own: any SuiteShowcaseStore, bundles: any SuiteShowcaseStore) { self.own = own; self.bundles = bundles }

    public var offers: [SuiteShowcaseOffer] { own.offers + bundles.offers }
    public var busy: Bool { own.busy || bundles.busy }
    /// "Not available" from one side is not worth showing while the other side has something to sell.
    public var message: String? {
        if let m = own.message, !own.offers.isEmpty || bundles.offers.isEmpty { return m }
        return bundles.offers.isEmpty && !own.offers.isEmpty ? nil : bundles.message
    }
    public func load() async {
        async let a: Void = own.load()
        async let b: Void = bundles.load()
        _ = await (a, b)
    }
    public func buy(_ id: String) async -> SuiteShowcaseOutcome {
        if own.offers.contains(where: { $0.id == id }) { return await own.buy(id) }
        let outcome = await bundles.buy(id)
        if outcome == .bought { await own.load() }
        return outcome
    }
    /// One App Store sync, so the person is asked to sign in once at most. The app's store then reads what it owns.
    public func restore() async { await bundles.restore(); await own.load() }
}

#if canImport(SwiftUI) && canImport(StoreKit)
/// The existing `SuitePaywallModel` behind the new screen. It changes nothing in how anything is bought or shared.
@MainActor @Observable
public final class SuiteModelShowcaseStore: SuiteShowcaseStore {
    private let model: SuitePaywallModel
    private let names: [String: String], details: [String: String]
    private let owns: @MainActor (_ productID: String, _ tier: SuiteTier?) -> Bool

    /// - Parameters:
    ///   - names: what the app calls its own products, by product id ("Example Pro"). The rest are Monthly, Yearly and Lifetime.
    ///   - details: the small line for the app's own products, by product id ("One time").
    ///   - owns: what is already unlocked. The default sells everything the App Store returns.
    public init(model: SuitePaywallModel, names: [String: String] = [:], details: [String: String] = [:],
                owns: @escaping @MainActor (_ productID: String, _ tier: SuiteTier?) -> Bool = { _, _ in false }) {
        self.model = model; self.names = names; self.details = details; self.owns = owns
    }

    public var offers: [SuiteShowcaseOffer] {
        model.plans.map { p in
            let term: SuiteShowcaseOffer.Term = switch p.kind {
            case .monthly: .monthly(trialDays: p.trialDays)
            case .yearly: .yearly(trialDays: p.trialDays)
            case .lifetime: .once
            }
            let name = switch p.kind { case .monthly: "monthly"; case .yearly: "yearly"; case .lifetime: "lifetime" }
            return SuiteShowcaseOffer(id: p.id, name: names[p.id] ?? SuiteShowcaseCopy.text(name), detail: details[p.id], displayPrice: p.displayPrice, price: p.price, term: term,
                                      owned: owns(p.id, p.tier), bundle: p.tier)
        }
    }
    public var busy: Bool { model.busy }
    /// The model reports in English. An app that translates those sentences in its own catalog keeps doing so.
    public var message: String? { model.message.map { NSLocalizedString($0, bundle: .main, value: $0, comment: "") } }
    public func load() async { await model.load() }

    public func buy(_ id: String) async -> SuiteShowcaseOutcome {
        guard model.plans.contains(where: { $0.id == id }) else { return .failed }
        model.selected = id
        // `purchased` stays true after a first purchase, so success is read from the callback the model makes for each one.
        let app = model.onPurchased
        let flag = Flag(), before = model.message
        model.onPurchased = { flag.fired = true; await app?() }
        await model.buySelected()
        model.onPurchased = app
        if flag.fired { return .bought }
        return model.message == before ? .cancelled : .failed
    }
    public func restore() async { await model.restore() }

    @MainActor private final class Flag { var fired = false }
}
#endif
