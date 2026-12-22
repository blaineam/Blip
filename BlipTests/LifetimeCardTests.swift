import XCTest
@testable import Blip

/// The Ultimate Lifetime card on the Pro screen: which product it sells and when it may show. Pure facts, no StoreKit.
final class LifetimeCardTests: XCTestCase {
    func testTheProductIsBlipsOwnUltimateLifetime() {
        XCTAssertEqual(LifetimeCard.productID, "com.blainemiller.Blip.suite.ultimate.lifetime")
        XCTAssertTrue(LifetimeCard.isLifetime(productID: LifetimeCard.productID))
    }

    func testNoSubscriptionOrPlainProIsReadAsTheLifetime() {
        for id in ["com.blainemiller.Blip.suite.ultimate.monthly", "com.blainemiller.Blip.suite.ultimate.yearly",
                   "com.blainemiller.Blip.suite.suite.monthly", "com.blainemiller.Blip.pro", ""] {
            XCTAssertFalse(LifetimeCard.isLifetime(productID: id), id)
        }
    }

    func testTheCardIsHiddenUntilTheStoreReturnsAPrice() {
        XCTAssertNil(LifetimeCard.offer(displayPrice: nil))
        XCTAssertNil(LifetimeCard.offer(displayPrice: ""))
        XCTAssertNil(LifetimeCard.offer(displayPrice: "  \n"))
    }

    func testTheCardShowsExactlyTheStoreKitPrice() {
        XCTAssertEqual(LifetimeCard.offer(displayPrice: " PRICE ")?.displayPrice, "PRICE")
    }
}
