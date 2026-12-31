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
    func purchase() async throws -> Bool { false }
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
    func purchase() async throws -> Bool { purchased = true; return true }
    func sync() async {}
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
