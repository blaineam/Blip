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
    func covers() async -> Bool { true }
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

    func testEntryHiddenWithoutProductsOrOwnership() async {
        let store = SuitePlansStore(facts: FakePlans())
        await store.refresh()
        XCTAssertFalse(store.showsEntry)
    }

    func testMemberFromAnotherAppSeesTheEntry() async {
        let store = SuitePlansStore(facts: FakePlans(), membership: Member())
        await store.refresh()
        XCTAssertTrue(store.showsEntry)
        XCTAssertTrue(store.isUnlocked)
    }

    func testBuyingTellsTheProStoreToReread() async {
        let store = SuitePlansStore(facts: FakePlans(loaded: listings))
        await store.refresh()
        XCTAssertTrue(store.showsEntry)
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
}
