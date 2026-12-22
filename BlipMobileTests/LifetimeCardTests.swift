import XCTest
@testable import BlipMobile

/// The Ultimate Lifetime card on iPhone and iPad: hidden until the store returns the product, bought once, never a subscription.
private actor FakeLifetime: LifetimeFacts {
    var price: String?
    var ownedNow: Bool
    var buyWorks: Bool
    private(set) var purchases = 0
    init(price: String?, owned: Bool = false, buyWorks: Bool = true) { self.price = price; ownedNow = owned; self.buyWorks = buyWorks }
    func displayPrice() async -> String? { price }
    func owned() async -> Bool { ownedNow }
    func purchase() async throws -> Bool {
        purchases += 1
        if buyWorks { ownedNow = true }
        return buyWorks
    }
}

@MainActor
final class LifetimeCardTests: XCTestCase {
    func testHiddenUntilTheStoreReturnsTheProduct() async {
        let store = LifetimeStore(facts: FakeLifetime(price: nil))
        XCTAssertFalse(store.isVisible, "before any answer")
        await store.refresh()
        XCTAssertFalse(store.isVisible, "the store returned nothing")
        XCTAssertNil(store.offer)
    }

    func testShownWithTheStorePriceOnce() async {
        let store = LifetimeStore(facts: FakeLifetime(price: "PRICE"))
        await store.refresh()
        XCTAssertTrue(store.isVisible)
        XCTAssertEqual(store.offer?.displayPrice, "PRICE")
    }

    func testHiddenOnceOwned() async {
        let store = LifetimeStore(facts: FakeLifetime(price: "PRICE", owned: true))
        await store.refresh()
        XCTAssertFalse(store.isVisible)
    }

    func testBuyingRefreshesTheEntitlementAndHidesTheCard() async {
        let facts = FakeLifetime(price: "PRICE")
        let store = LifetimeStore(facts: facts)
        await store.refresh()
        var refreshed = false
        await store.buy { refreshed = true }
        XCTAssertTrue(refreshed)
        XCTAssertFalse(store.isVisible)
        let purchases = await facts.purchases
        XCTAssertEqual(purchases, 1)
    }

    func testACancelledPurchaseChangesNothing() async {
        let store = LifetimeStore(facts: FakeLifetime(price: "PRICE", buyWorks: false))
        await store.refresh()
        var refreshed = false
        await store.buy { refreshed = true }
        XCTAssertFalse(refreshed)
        XCTAssertTrue(store.isVisible)
    }

    #if canImport(MillerSuite)
    func testTheSharedPackageReadsItAsUltimateLifetimeAndNeverAsMonthly() {
        XCTAssertTrue(LifetimeCard.parsesAsUltimateLifetime)
        XCTAssertFalse(LifetimeCard.isSubscriptionPeriod(LifetimeCard.productID))
        XCTAssertTrue(LifetimeCard.isSubscriptionPeriod("com.blainemiller.Blip.suite.ultimate.monthly"))
    }
    #endif
}
