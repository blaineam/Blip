import MillerSuite
import SwiftUI
import XCTest
@testable import BlipMobile

/// A Suite or Ultimate plan unlocks Blip Pro. StoreKit and membership answers are faked.
private actor FakePlans: SuiteStoreFacts {
    var owned: Set<String>
    var loaded: [SuiteListing]
    var synced = false
    init(owned: Set<String> = [], loaded: [SuiteListing] = []) { self.owned = owned; self.loaded = loaded }
    func listings() async -> [SuiteListing] { loaded }
    func ownedIDs() async -> Set<String> { owned }
    func purchase(_ plan: SuitePlans.Plan) async throws -> SuitePurchaseOutcome {
        owned.insert(plan.productID)
        return .purchased
    }
    func sync() async { synced = true }
    func clear() { owned = [] }
}

private struct NoPurchase: ProStoreFacts {
    func hasVerifiedPurchase() async -> Bool { false }
    func displayPrice() async -> String? { nil }
    func purchase() async throws -> SuitePurchaseOutcome { .cancelled }
    func sync() async {}
}

private struct Member: ProSuiteFacts {
    var held: SuiteMemberPlan?
    func covers() async -> Bool { true }
    func plan() async -> SuiteMemberPlan? { held }
}

/// Blip Pro with a price, so the plans screen has its own product to sell.
private actor PricedPro: ProStoreFacts {
    var purchased = false
    func hasVerifiedPurchase() async -> Bool { purchased }
    func displayPrice() async -> String? { "PRICE" }
    func purchase() async throws -> SuitePurchaseOutcome { purchased = true; return .purchased }
    func sync() async {}
}

/// Blip Pro whose purchase ends the given way.
private struct Ends: ProStoreFacts {
    let outcome: SuitePurchaseOutcome
    func hasVerifiedPurchase() async -> Bool { false }
    func displayPrice() async -> String? { "PRICE" }
    func purchase() async throws -> SuitePurchaseOutcome { outcome }
    func sync() async {}
}

/// A membership that answers only when told to, as one read from another app's purchases can.
private actor SlowMember: ProSuiteFacts {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var open = false
    private(set) var asked = false
    func covers() async -> Bool {
        asked = true
        if !open { await withCheckedContinuation { waiting.append($0) } }
        return true
    }
    func plan() async -> SuiteMemberPlan? { SuiteMemberPlan(isUltimate: true, isLifetime: true) }
    func answer() {
        open = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private struct Before2026: ProOriginalPurchaseFacts {
    func originalPurchase() async -> OriginalPurchase? {
        OriginalPurchase(date: EarlierBuyer.freeSince.addingTimeInterval(-86_400), isProduction: true)
    }
}

@MainActor
final class SuiteGatingTests: XCTestCase {
    private func defaults(_ name: String) -> UserDefaults {
        let id = "com.blainemiller.BlipMobileTests.suite-\(name)"
        let d = UserDefaults(suiteName: id)!
        d.removePersistentDomain(forName: id)
        return d
    }

    private var listings: [SuiteListing] {
        SuitePlans.Plan.allCases.map { SuiteListing(plan: $0, displayPrice: "PRICE") }
    }

    func testEveryPlanUnlocksProAndALapseLocksAgain() async {
        for plan in SuitePlans.Plan.allCases {
            let facts = FakePlans(owned: [plan.productID])
            let store = ProStore(defaults: defaults(plan.rawValue), facts: NoPurchase(), plans: facts)
            await store.refresh()
            XCTAssertEqual(store.source, .suite, plan.rawValue)
            for feature in ProFeature.allCases { XCTAssertTrue(store.allows(feature), "\(plan) \(feature)") }
            await facts.clear()
            await store.refresh()
            XCTAssertNil(store.source, plan.rawValue)
        }
    }

    func testAMemberFromAnotherAppIsUnlockedAndSoldNothingTheyHave() async {
        let store = SuitePlansStore(facts: FakePlans(loaded: listings), membership: Member())
        await store.refresh()
        XCTAssertTrue(store.isUnlocked)
        // The plan behind the membership cannot be read, so nothing it might include is sold.
        for plan in SuitePlans.Plan.allCases { XCTAssertFalse(store.canBuy(plan), plan.rawValue) }
    }

    func testAnUltimateMemberCanStillBuyOnlyTheLifetime() async {
        let store = SuitePlansStore(facts: FakePlans(loaded: listings),
                                    membership: Member(held: SuiteMemberPlan(isUltimate: true, isLifetime: false)))
        await store.refresh()
        XCTAssertEqual(SuitePlans.Plan.allCases.filter(store.canBuy), [.lifetime])
    }

    func testBuyingTellsTheProStoreToReread() async {
        let store = SuitePlansStore(facts: FakePlans(loaded: listings))
        await store.refresh()
        XCTAssertEqual(store.listings.count, 5)
        var changed = false
        await store.buy(.lifetime, onChange: { changed = true })
        XCTAssertTrue(changed)
        XCTAssertTrue(store.isUnlocked)
        XCTAssertFalse(store.canBuy(.suiteMonthly))
    }

    func testRestoreWithNothingSaysSo() async {
        let facts = FakePlans()
        let store = SuitePlansStore(facts: facts)
        await store.restore(onChange: {})
        let synced = await facts.synced
        XCTAssertTrue(synced)
        XCTAssertNotNil(store.message)
    }

    // MARK: The plans screen's store

    private func paywall(_ name: String, owned: Set<String> = [], original: ProOriginalPurchaseFacts? = nil) -> BlipPaywallStore {
        // Both read the same plans, as they do in the app: a plan bought here unlocks Blip Pro.
        let facts = FakePlans(owned: owned, loaded: listings)
        return BlipPaywallStore(pro: ProStore(defaults: defaults(name), facts: PricedPro(), plans: facts, original: original),
                                plans: SuitePlansStore(facts: facts))
    }

    func testThePlansScreenSellsBlipProAndTheFivePlans() async {
        let screen = paywall("screen")
        await screen.load()
        XCTAssertEqual(screen.offers.map(\.id), [ProAccess.productID] + SuitePlans.productIDs)
        XCTAssertTrue(screen.offers.allSatisfy { !$0.owned })
        XCTAssertNil(screen.offers[0].bundle)
        XCTAssertEqual(screen.offers.dropFirst().map(\.bundle), [.suite, .suite, .ultimate, .ultimate, .ultimate])
        XCTAssertFalse(screen.busy)
        XCTAssertNil(screen.message)
    }

    func testAnEarlierBuyerOwnsBlipProButCanStillBuyPlans() async {
        let screen = paywall("earlier", original: Before2026())
        await screen.load()
        XCTAssertEqual(screen.offers.filter(\.owned).map(\.id), [ProAccess.productID])
    }

    func testBuyingBlipProAndAPlanMarksThemOwned() async {
        let pro = paywall("buy-pro")
        await pro.load()
        let bought = await pro.buy(ProAccess.productID)
        XCTAssertEqual(bought, .bought)
        XCTAssertEqual(pro.offers.first?.owned, true)

        let plan = paywall("buy-plan")
        await plan.load()
        let outcome = await plan.buy(SuitePlans.Plan.lifetime.productID)
        XCTAssertEqual(outcome, .bought)
        XCTAssertTrue(plan.offers.allSatisfy(\.owned), "the lifetime leaves nothing to sell")
        let unknown = await plan.buy("nothing")
        XCTAssertEqual(unknown, .failed)
    }

    func testARunningSubscriptionIsWarnedBeforeAOneTimePurchase() async {
        let screen = paywall("warned", owned: [SuitePlans.Plan.suiteMonthly.productID])
        await screen.load()
        let lifetime = screen.offers.first { $0.id == SuitePlans.Plan.lifetime.productID }
        XCTAssertNotNil(lifetime?.terms)
        XCTAssertEqual(lifetime?.owned, false)
    }

    func testRestoreSaysWhatItFound() async {
        let nothing = paywall("restore-none")
        await nothing.restore()
        XCTAssertNotNil(nothing.message)
        let earlier = paywall("restore-earlier", original: Before2026())
        await earlier.restore()
        XCTAssertEqual(earlier.message, "Purchases restored.")
    }

    func testNothingIsOfferedOrSoldBeforeTheMembershipAnswers() async {
        let member = SlowMember()
        let facts = FakePlans(loaded: listings)
        let store = SuitePlansStore(facts: facts, membership: member)
        let loading = Task { await store.refresh() }
        while await !member.asked { await Task.yield() }
        XCTAssertTrue(store.listings.isEmpty)
        let buying = Task { await store.buy(.ultimateYearly, onChange: {}) }
        for _ in 0..<20 { await Task.yield() }
        await member.answer()
        await loading.value
        let outcome = await buying.value
        XCTAssertNil(outcome, "a lifetime member is sold nothing")
        let owned = await facts.owned
        XCTAssertTrue(owned.isEmpty)
        XCTAssertEqual(store.listings.count, 5)
        XCTAssertTrue(store.isMember)
    }

    func testBlipProSaysWhyAPurchaseDidNotFinish() async {
        let cases: [(SuitePurchaseOutcome, SuiteShowcaseOutcome)] = [(.pending, .pending), (.unverified, .failed), (.unavailable, .failed)]
        for (purchase, expected) in cases {
            let screen = BlipPaywallStore(pro: ProStore(defaults: defaults("ends-\(expected)"), facts: Ends(outcome: purchase)),
                                          plans: SuitePlansStore(facts: FakePlans()))
            let outcome = await screen.buy(ProAccess.productID)
            XCTAssertEqual(outcome, expected)
            XCTAssertNotNil(screen.message)
            XCTAssertEqual(screen.message, purchase.message)
        }
        let cancelled = BlipPaywallStore(pro: ProStore(defaults: defaults("ends-cancel"), facts: Ends(outcome: .cancelled)),
                                         plans: SuitePlansStore(facts: FakePlans()))
        let outcome = await cancelled.buy(ProAccess.productID)
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertNil(cancelled.message)
    }

    func testOldMessagesDoNotOutliveTheScreen() async {
        let pro = ProStore(defaults: defaults("stale"), facts: PricedPro(), original: Before2026())
        let plans = SuitePlansStore(facts: FakePlans())
        let first = BlipPaywallStore(pro: pro, plans: plans)
        await first.restore()
        XCTAssertNil(plans.message, "Blip Pro was found, so nothing is missing")
        XCTAssertEqual(first.message, "Purchases restored.")
        plans.message = "old"
        pro.message = "old"
        let next = BlipPaywallStore(pro: pro, plans: plans)
        next.forgetMessages()
        XCTAssertNil(next.message)
    }

    func testAMemberFromAnotherAppIsToldUltimateDoesNotReplaceTheirPlan() async {
        func screen(_ name: String, owned: Set<String> = [], member: SuiteMemberPlan) async -> BlipPaywallStore {
            let facts = FakePlans(owned: owned, loaded: listings)
            let store = BlipPaywallStore(pro: ProStore(defaults: defaults(name), facts: PricedPro(), plans: facts),
                                         plans: SuitePlansStore(facts: facts, membership: Member(held: member)))
            await store.load()
            return store
        }
        let suite = SuiteMemberPlan(isUltimate: false, isLifetime: false)
        let elsewhere = await screen("elsewhere", member: suite)
        XCTAssertNotNil(elsewhere.message)
        let here = await screen("here", owned: [SuitePlans.Plan.suiteMonthly.productID], member: suite)
        XCTAssertNil(here.message, "the same app upgrades its own subscription")
        let ultimate = await screen("ultimate", member: SuiteMemberPlan(isUltimate: true, isLifetime: false))
        XCTAssertNil(ultimate.message, "no Ultimate subscription is for sale")
    }

    /// Every line on the screen is about something this platform really locks.
    func testTheIPhoneScreenPromisesNothingThatIsMacOnly() {
        let words = String(describing: BlipPaywallCopy.sections) + BlipPaywallCopy.headline + BlipPaywallCopy.subheadline
        for macOnly in ["Keep Awake", "menu bar", "Helper", "schedule", "Drive health"] {
            XCTAssertFalse(words.localizedCaseInsensitiveContains(macOnly), macOnly)
        }
        XCTAssertEqual(SuiteShowcaseContent.blip().sections.count, BlipPaywallCopy.sections.count)
    }

    func testThePlansScreenIsDrawn() {
        let hosted = Hosted(BlipPlansView(pro: ProStore(defaults: defaults("drawn"), facts: PricedPro()),
                                          plans: SuitePlansStore(facts: FakePlans(loaded: listings))))
        defer { hosted.close() }
        hosted.settle()
        XCTAssertTrue(hosted.accessibilityStrings.contains("ProManageSubscription"))
        for art in [AnyView(PaywallHeroArt()), AnyView(PaywallSpeedArt()), AnyView(PaywallRouteArt()), AnyView(PaywallMenuBarArt()),
                    AnyView(PaywallSymbolArt(symbol: "cable.connector", tint: .blue))] {
            let drawn = Hosted(art, width: 353, height: 240)
            drawn.close()
        }
        XCTAssertNil(BlipPlansView.thanks(nil))
        XCTAssertNotEqual(BlipPlansView.thanks(.earlierBuyer), BlipPlansView.thanks(.store))
    }
}
