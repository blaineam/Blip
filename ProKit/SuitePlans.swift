//
//  SuitePlans.swift
//  Blip
//
//  The Miller Suite plans Blip sells: Suite and Ultimate subscriptions and the one-time Ultimate
//  Lifetime, shown on the plans screen (Paywall/). Every one of them unlocks Blip Pro (Blip is a utility app). Names of the products and
//  the pure rules live here; prices only ever come from StoreKit. Used by the App Store builds.
//

import Foundation
#if APPSTORE || os(iOS)
import StoreKit
#endif

enum SuitePlans {
    static let bundleID = "com.blainemiller.Blip"

    enum Plan: String, CaseIterable, Sendable {
        case suiteMonthly = "suite.monthly"
        case suiteYearly = "suite.yearly"
        case ultimateMonthly = "ultimate.monthly"
        case ultimateYearly = "ultimate.yearly"
        case lifetime = "ultimate.lifetime"

        /// `<bundle>.suite.<tier>.<period>`
        var productID: String { "\(SuitePlans.bundleID).suite.\(rawValue)" }
        var isSubscription: Bool { self != .lifetime }
        var isYearly: Bool { self == .suiteYearly || self == .ultimateYearly }
        var isUltimate: Bool { self != .suiteMonthly && self != .suiteYearly }

        init?(productID: String) {
            guard let plan = Plan.allCases.first(where: { $0.productID == productID }) else { return nil }
            self = plan
        }
    }

    static var productIDs: [String] { Plan.allCases.map(\.productID) }

    /// Owning any one of the plans unlocks Blip Pro.
    static func unlocks(_ ownedIDs: Set<String>) -> Bool { !ownedIDs.isDisjoint(with: productIDs) }

    /// Nothing is sold twice: not a plan already owned, not a tier a membership already covers,
    /// and nothing at all beside a lifetime. A higher tier or the lifetime can still be bought.
    static func canBuy(_ plan: Plan, ownedIDs: Set<String>, member: Bool = false, memberPlan: SuiteMemberPlan? = nil) -> Bool {
        let owned = Set(ownedIDs.compactMap { Plan(productID: $0) })
        if owned.contains(plan) || owned.contains(.lifetime) { return false }
        var held = owned.map { SuiteMemberPlan(isUltimate: $0.isUltimate, isLifetime: false) }
        if member {
            // A membership whose plan cannot be read: sell nothing it might already include.
            guard let memberPlan else { return false }
            held.append(memberPlan)
        }
        if held.contains(where: \.isLifetime) { return false }
        if held.contains(where: \.isUltimate) { return plan == .lifetime }
        return held.isEmpty || plan.isUltimate
    }
}

/// The bundle plan a membership holds.
struct SuiteMemberPlan: Equatable, Sendable {
    var isUltimate: Bool
    var isLifetime: Bool
}

#if APPSTORE || os(iOS)
/// One plan as the store returned it.
struct SuiteListing: Equatable, Sendable, Identifiable {
    let plan: SuitePlans.Plan
    let displayPrice: String
    /// Length of the free trial this person would get, or nil.
    var trialDays: Int?
    /// For the "Save N%" line; the screen shows `displayPrice`.
    var price: Decimal = 0
    var id: String { plan.productID }
}

enum SuitePurchaseOutcome: Sendable {
    case purchased, pending, unverified, cancelled
    /// The store returned no such product, so nothing was asked of the person.
    case unavailable

    /// What to tell the person, or nil when there is nothing to say.
    var message: String? {
        switch self {
        case .pending: return String(localized: "The purchase is waiting for approval.")
        case .unverified: return String(localized: "The purchase could not be verified.")
        case .unavailable: return String(localized: "This purchase is not available right now. Try again in a moment.")
        case .purchased, .cancelled: return nil
        }
    }
}

/// StoreKit facts for the plans, behind a protocol so tests drive the screen and the gate.
protocol SuiteStoreFacts: Sendable {
    /// The plans the store returns, in the order of `SuitePlans.Plan`.
    func listings() async -> [SuiteListing]
    /// Plan product ids with a verified, unrevoked entitlement in this app.
    func ownedIDs() async -> Set<String>
    func purchase(_ plan: SuitePlans.Plan) async throws -> SuitePurchaseOutcome
    func sync() async
}

struct StoreKitSuitePlanFacts: SuiteStoreFacts {
    func listings() async -> [SuiteListing] {
        let products = (try? await Product.products(for: SuitePlans.productIDs)) ?? []
        var out: [SuiteListing] = []
        for plan in SuitePlans.Plan.allCases {
            guard let product = products.first(where: { $0.id == plan.productID }) else { continue }
            out.append(SuiteListing(plan: plan, displayPrice: product.displayPrice, trialDays: await Self.trialDays(of: product), price: product.price))
        }
        return out
    }

    /// Only a free trial this person is still eligible for.
    private static func trialDays(of product: Product) async -> Int? {
        guard let sub = product.subscription, let offer = sub.introductoryOffer, offer.paymentMode == .freeTrial,
              await sub.isEligibleForIntroOffer else { return nil }
        let value = offer.period.value
        switch offer.period.unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        @unknown default: return nil
        }
    }

    func ownedIDs() async -> Set<String> {
        var out: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil, SuitePlans.Plan(productID: tx.productID) != nil {
                out.insert(tx.productID)
            }
        }
        return out
    }

    func purchase(_ plan: SuitePlans.Plan) async throws -> SuitePurchaseOutcome {
        guard let product = try await Product.products(for: [plan.productID]).first else { return .unavailable }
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

/// The app's own Suite purchases as one more way to hold Pro. A union member: it never takes anything away.
struct SuitePurchaseProvider: ProProvider {
    let facts: SuiteStoreFacts
    func grant() async -> ProSource? { SuitePlans.unlocks(await facts.ownedIDs()) ? .suite : nil }
}

@MainActor
final class SuitePlansStore: ObservableObject {
    static let shared = SuitePlansStore(facts: StoreKitSuitePlanFacts(), membership: SuitePlansStore.liveMembership())

    @Published private(set) var listings: [SuiteListing] = []
    @Published private(set) var ownedIDs: Set<String> = []
    /// A Suite or Ultimate membership bought anywhere covers Blip.
    @Published private(set) var isMember = false
    @Published private(set) var memberPlan: SuiteMemberPlan?
    @Published private(set) var isWorking = false
    @Published var message: String?

    private let facts: SuiteStoreFacts
    private let membership: ProSuiteFacts?
    /// Refreshes numbered in the order they were asked for, and the newest one applied.
    private var started = 0
    private var applied = 0

    init(facts: SuiteStoreFacts, membership: ProSuiteFacts? = nil) {
        self.facts = facts
        self.membership = membership
    }

    private static func liveMembership() -> ProSuiteFacts? {
        #if canImport(MillerSuite)
        return MillerSuiteFacts()
        #else
        return nil
        #endif
    }

    /// Anything that unlocks Pro through the Suite.
    var isUnlocked: Bool { isMember || SuitePlans.unlocks(ownedIDs) }
    func canBuy(_ plan: SuitePlans.Plan) -> Bool {
        SuitePlans.canBuy(plan, ownedIDs: ownedIDs, member: isMember, memberPlan: memberPlan)
    }

    /// Nothing is published until the membership has answered too: a plan shown before that
    /// could be one the person already has.
    func refresh() async {
        started += 1
        let mine = started
        let owned = await facts.ownedIDs()
        let loaded = await facts.listings()
        let member = await membership?.covers() ?? false
        let plan = member ? await membership?.plan() : nil
        guard mine > applied else { return }
        applied = mine
        ownedIDs = owned
        isMember = member
        memberPlan = plan
        // A later failed load keeps what was already shown.
        if !loaded.isEmpty { listings = loaded }
    }

    /// Buys a plan; `onChange` lets the Pro store re-read what unlocks.
    @discardableResult
    func buy(_ plan: SuitePlans.Plan, onChange: @MainActor () async -> Void) async -> SuitePurchaseOutcome? {
        isWorking = true
        defer { isWorking = false }
        // Never decide what may be sold before knowing what is already held.
        if applied == 0 { await refresh() }
        guard canBuy(plan) else { return nil }
        message = nil
        do {
            let outcome = try await facts.purchase(plan)
            if outcome == .purchased {
                await refresh()
                await onChange()
            }
            message = outcome.message
            return outcome
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func restore(onChange: @MainActor () async -> Void) async {
        isWorking = true
        defer { isWorking = false }
        message = nil
        await facts.sync()
        await refresh()
        await onChange()
        if !isUnlocked { message = String(localized: "No earlier purchase was found for this Apple Account.") }
    }
}
#endif
