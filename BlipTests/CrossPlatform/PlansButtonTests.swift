import XCTest
#if os(iOS)
@testable import BlipMobile
#else
@testable import Blip
#endif

/// The loud / quiet / hidden rule of the plans button on the main screens.
@MainActor
final class PlansButtonTests: XCTestCase {
    func testNothingPaidIsLoudOnceKnown() {
        XCTAssertEqual(PlansButtonStyle.resolve(source: nil, resolved: true, sellsPlans: true), .loud)
    }

    func testEveryWayOfHavingPaidIsQuiet() {
        for source in [ProSource.store, .earlierBuyer, .license, .suite] {
            for resolved in [false, true] {
                XCTAssertEqual(PlansButtonStyle.resolve(source: source, resolved: resolved, sellsPlans: true), .quiet, "\(source)")
            }
        }
    }

    func testNotKnownYetNeverFlashesLoud() {
        XCTAssertEqual(PlansButtonStyle.resolve(source: nil, resolved: false, sellsPlans: true), .quiet)
    }

    func testABuildThatSellsNothingHidesIt() {
        for source in [nil, ProSource.license] {
            XCTAssertEqual(PlansButtonStyle.resolve(source: source, resolved: true, sellsPlans: false), .hidden)
        }
    }

    func testTheButtonFollowsTheStore() {
        let suite = "com.blainemiller.BlipTests.plans.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ProStore(defaults: defaults)
        let button = PlansButton(pro: store, sellsPlans: true)
        XCTAssertEqual(button.style, .quiet, "not resolved yet")
        store.setSourceForTesting(nil)
        XCTAssertEqual(button.style, .loud)
        store.setSourceForTesting(.suite)
        XCTAssertEqual(button.style, .quiet)
    }
}
