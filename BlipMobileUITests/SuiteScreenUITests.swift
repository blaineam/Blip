import StoreKitTest
import XCTest

/// The Miller Suite screen against the local StoreKit configuration `Suite.storekit`, whose
/// prices are made-up samples: Settings, Blip Pro, Miller Suite plans.
final class SuiteScreenUITests: XCTestCase {
    func testSuiteScreenShowsAllPlans() throws {
        let session = try SKTestSession(configurationFileNamed: "Suite")
        session.disableDialogs = true
        session.clearTransactions()
        // Also keeps the session alive for the whole test.
        defer { session.clearTransactions() }

        let app = launchBlip(.seeded, ["-BlipUITestFree", "1"])
        tap(app.el("overview.settings"), expecting: app.navigationBars["Settings"])
        app.scrollTo(app.el("settings.pro"))
        app.el("settings.pro").tap()
        let entry = app.el("SuiteEntry")
        XCTAssertTrue(entry.waitForExistence(timeout: 60), "the plans never loaded from Suite.storekit")
        app.scrollTo(entry)
        entry.tap()

        for plan in ["suite.monthly", "suite.yearly", "ultimate.monthly", "ultimate.yearly", "ultimate.lifetime"] {
            wait(app.el("SuitePlan.\(plan)"), 30)
        }
        wait(app.el("SuiteSubscribeButton"))
        wait(app.el("SuiteRestoreButton"))
        wait(app.el("SuiteRedeemButton"))
        wait(app.el("SuiteTermsLink"))
        wait(app.el("SuitePrivacyLink"))

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "suite-plans"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
