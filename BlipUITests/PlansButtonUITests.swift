import XCTest

/// The plans button at the foot of the menu bar panel. Only the App Store build sells plans, so run
/// with SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG APPSTORE" for the free and paid cases.
final class PlansButtonUITests: XCTestCase {
    #if APPSTORE
    func testFreeAppShowsTheButtonAndOneClickOpensThePlans() {
        let app = launchBlip(["-BlipUITestFree", "1"])
        let button = wait(app.el("SuitePlansButton"))
        XCTAssertEqual(button.label, "Plans")
        attach(app, "panel-free")
        button.click()
        XCTAssertTrue(app.el("SuiteShowcaseHeadline").waitForExistence(timeout: 30))
    }

    func testPaidAppKeepsAQuietButtonInTheSamePlace() {
        let app = launchBlip()
        XCTAssertEqual(wait(app.el("SuitePlansButton")).label, "Manage plans")
        attach(app, "panel-paid")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.popoverWindow.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    #else
    func testTheDirectBuildSellsNothingAndHasNoButton() {
        let app = launchBlip(["-BlipUITestFree", "1"])
        wait(app.el("popover.settings"))
        XCTAssertFalse(app.el("SuitePlansButton").exists)
    }
    #endif
}
