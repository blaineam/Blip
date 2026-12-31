import XCTest

/// The plans button on the Overview screen: there free and paid, and one tap to the plans.
final class PlansButtonUITests: XCTestCase {
    func testFreeAppShowsTheButtonAndOneTapOpensThePlans() {
        let app = launchBlip(.seeded, ["-BlipUITestFree", "1"])
        let button = wait(app.el("SuitePlansButton"))
        XCTAssertEqual(button.label, "Plans")
        attach("overview-free")
        button.tap()
        wait(app.el("SuiteShowcaseHeadline"), 30)
    }

    func testPaidAppKeepsAQuietButtonInTheSamePlace() {
        let app = launchBlip()
        let button = wait(app.el("SuitePlansButton"))
        XCTAssertEqual(button.label, "Manage plans")
        attach("overview-paid")
        button.tap()
        wait(app.el("SuiteShowcaseHeadline"), 30)
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
