import XCTest
import StoreKitTest

/// App Review screenshot of the Ultimate Lifetime purchase: the real Pro screen (Settings, Blip Pro) against a StoreKit test
/// configuration (STOREKIT_CONFIG, written at run time by Tools/review-shot/run-review-shot.sh with the private prices; never committed).
/// Runs without -UITestMode, because the hermetic mode has no App Store. Saves the PNG to REVIEW_SHOT_OUT. Run in the Hank guest only.
final class BlipReviewShotUITests: XCTestCase {
    private var storeKit: SKTestSession?

    func testUltimateLifetimeReviewScreenshot() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let out = try XCTUnwrap(env["REVIEW_SHOT_OUT"], "REVIEW_SHOT_OUT not set")
        let cfg = try XCTUnwrap(env["STOREKIT_CONFIG"], "STOREKIT_CONFIG not set")
        let session = try SKTestSession(contentsOf: URL(fileURLWithPath: cfg))
        session.disableDialogs = true
        session.clearTransactions()
        storeKit = session
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let settings = app.descendants(matching: .any)["overview.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 60), "the overview never came up")
        settings.tap()
        let pro = app.descendants(matching: .any)["settings.pro"]
        var swipes = 0
        while !pro.waitForExistence(timeout: 2) && swipes < 6 { app.swipeUp(); swipes += 1 }
        pro.tap()
        let card = app.staticTexts["Ultimate Lifetime"]
        XCTAssertTrue(card.waitForExistence(timeout: 60), "the Ultimate Lifetime card must load from the StoreKit configuration")
        let screen = app.windows.firstMatch.frame
        swipes = 0
        while !(card.isHittable && card.frame.maxY < screen.height * 0.6) && swipes < 12 { app.swipeUp(velocity: .slow); swipes += 1 }
        sleep(2)
        XCTAssertTrue(card.isHittable)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out))
        app.terminate()
    }
}
