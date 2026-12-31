import XCTest
#if os(iOS)
@testable import BlipMobile
#else
@testable import Blip
#endif

/// The pure rules behind the Miller Suite screen: which products it sells, what they unlock,
/// and what can still be bought.
final class SuitePlansTests: XCTestCase {
    func testSellsExactlyTheFivePlans() {
        let b = "com.blainemiller.Blip"
        XCTAssertEqual(SuitePlans.productIDs, [
            "\(b).suite.suite.monthly", "\(b).suite.suite.yearly",
            "\(b).suite.ultimate.monthly", "\(b).suite.ultimate.yearly",
            "\(b).suite.ultimate.lifetime",
        ])
    }

    func testAnyPlanUnlocksAndNothingElseDoes() {
        for id in SuitePlans.productIDs { XCTAssertTrue(SuitePlans.unlocks([id]), id) }
        XCTAssertFalse(SuitePlans.unlocks([]))
        XCTAssertFalse(SuitePlans.unlocks(["com.blainemiller.Blip.pro", "com.example.other.suite.ultimate.yearly"]))
    }

    func testAMembershipIsNotSoldItsOwnTierAgain() {
        let all = SuitePlans.Plan.allCases
        func left(_ plan: SuiteMemberPlan?) -> [SuitePlans.Plan] {
            all.filter { SuitePlans.canBuy($0, ownedIDs: [], member: true, memberPlan: plan) }
        }
        XCTAssertEqual(left(nil), [], "a plan that cannot be read")
        XCTAssertEqual(left(SuiteMemberPlan(isUltimate: false, isLifetime: false)), [.ultimateMonthly, .ultimateYearly, .lifetime])
        XCTAssertEqual(left(SuiteMemberPlan(isUltimate: true, isLifetime: false)), [.lifetime])
        XCTAssertEqual(left(SuiteMemberPlan(isUltimate: true, isLifetime: true)), [])
        let ultimate: Set = [SuitePlans.Plan.ultimateYearly.productID]
        XCTAssertEqual(all.filter { SuitePlans.canBuy($0, ownedIDs: ultimate) }, [.lifetime])
    }

    func testOwnedPlansAreNotSoldAgain() {
        let monthly: Set = [SuitePlans.Plan.suiteMonthly.productID]
        XCTAssertFalse(SuitePlans.canBuy(.suiteMonthly, ownedIDs: monthly))
        XCTAssertTrue(SuitePlans.canBuy(.lifetime, ownedIDs: monthly))
        let lifetime: Set = [SuitePlans.Plan.lifetime.productID]
        for plan in SuitePlans.Plan.allCases { XCTAssertFalse(SuitePlans.canBuy(plan, ownedIDs: lifetime), plan.rawValue) }
    }
}
