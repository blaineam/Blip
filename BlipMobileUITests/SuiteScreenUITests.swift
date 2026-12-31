import StoreKitTest
import XCTest

/// The plans screen against the local StoreKit configuration `Suite.storekit` (written by
/// Scripts/sync-paywall-art.sh with placeholder prices): Settings, Blip Pro.
final class SuiteScreenUITests: XCTestCase {
    func testPlansScreenSellsBlipProAndBothBundles() throws {
        let session = try SKTestSession(configurationFileNamed: "Suite")
        session.disableDialogs = true
        session.clearTransactions()
        // Also keeps the session alive for the whole test.
        defer { session.clearTransactions() }

        let app = launchBlip(.seeded, ["-BlipUITestFree", "1"])
        tap(app.el("overview.settings"), expecting: app.navigationBars["Settings"])
        app.scrollTo(app.el("settings.pro"))
        app.el("settings.pro").tap()

        wait(app.el("SuiteShowcaseHeadline"), 30)
        wait(app.el("SuiteOffer.com.blainemiller.Blip.pro"), 60)
        for id in ["SuiteShowcaseBuy", "SuiteShowcaseRestore", "SuiteShowcaseTerms", "SuiteShowcasePrivacy", "ProManageSubscription"] {
            wait(app.el(id))
        }
        attach("plans")

        let ultimate = app.el("SuiteBundle.ultimate")
        app.scrollTo(ultimate, maxSwipes: 12)
        wait(ultimate).tap()
        for plan in ["ultimate.monthly", "ultimate.yearly", "ultimate.lifetime"] {
            wait(app.el("SuiteOffer.com.blainemiller.Blip.suite.\(plan)"), 30)
        }
        wait(app.el("SuiteRenewalLine"))
        attach("plans-ultimate")

        let suite = app.el("SuiteBundle.suite")
        app.scrollTo(suite)
        wait(suite).tap()
        for plan in ["suite.monthly", "suite.yearly"] {
            wait(app.el("SuiteOffer.com.blainemiller.Blip.suite.\(plan)"), 30)
        }

        app.el("SuiteShowcaseBack").tap()
        wait(app.el("SuiteOffer.com.blainemiller.Blip.pro"))
        app.el("SuiteShowcaseClose").tap()
        wait(app.navigationBars["Settings"])
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
