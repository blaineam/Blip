import XCTest
import SwiftUI
import AppIntents
@testable import Blip

/// The purchase screen and the locked-feature controls, in each entitlement state.
@MainActor
final class ProScreensTests: XCTestCase {
    private var pro: ProState!
    private var savedMessage: String?

    override func setUp() async throws {
        pro = ProState()
        savedMessage = ProStore.shared.message
        ProStore.shared.message = nil
        // A price already in hand, so the sheet never asks the App Store for one.
        ProStore.shared.setDisplayPriceForScreenshot("$0.00")
        AX.enable()
    }
    override func tearDown() async throws {
        ProStore.shared.message = savedMessage
        ProStore.shared.setDisplayPriceForScreenshot(nil)
        AX.enable(false)
        pro.restore()
    }

    /// Showing the sheet refreshes the store, so the state under test is applied after that.
    private func sheet(_ source: ProSource?, onDone: (() -> Void)? = nil) async -> ViewHost.Rendered {
        let r = await ViewHost.live(ProSheet(onDone: onDone), width: 720, height: 1600)
        await settle(400)
        pro.set(source)
        await settle()
        return r
    }

    func testAFreeUserIsOfferedTheRouteThisBuildSells() async {
        let r = await sheet(nil)
        defer { r.close() }
        let ids = AX.identifiers(r.host)
        XCTAssertTrue(ids.isSuperset(of: ["ProTitle", "ProSupportNote"]), "\(ids)")
        XCTAssertFalse(ids.contains("ProUnlocked"))
        XCTAssertFalse(ids.contains("ProDoneButton"), "no Done button when the sheet is a settings tab")
        if ProBuild.isFreeOnlyBuild {
            XCTAssertTrue(ids.isSuperset(of: ["ProAppStoreLink", "ProLicenceField", "ProLicenceActivate"]), "\(ids)")
            XCTAssertFalse(ids.contains("ProBuyButton"), "the direct download sells nothing")
        } else {
            XCTAssertTrue(ids.isSuperset(of: ["ProPlansButton", "ProRestoreButton"]), "\(ids)")
            XCTAssertFalse(ids.contains("ProLicenceField"), "Apple builds take no license keys")
        }
    }

    func testAnOwnerSeesUnlockedAndCanDismiss() async {
        var dismissed = false
        let r = await sheet(.store, onDone: { dismissed = true })
        defer { r.close() }
        let ids = AX.identifiers(r.host)
        XCTAssertTrue(ids.contains("ProUnlocked"), "\(ids)")
        XCTAssertFalse(ids.contains("ProBuyButton"))
        XCTAssertFalse(ids.contains("ProAppStoreLink"))
        XCTAssertFalse(ids.contains("ProLicenceRemove"))
        AX.press("ProDoneButton", in: r.host)
        await waitUntil("Done") { dismissed }
    }

    func testALicenceHolderCanRemoveTheKey() async {
        let r = await sheet(.license)
        ProStore.shared.message = "Note"
        await settle()
        defer { r.close() }
        XCTAssertTrue(AX.identifiers(r.host).contains("ProLicenceRemove"))
    }

    #if APPSTORE
    func testThePlansScreenKeepsTheTermsAndRestoreInView() async {
        pro.set(nil)
        let r = await ViewHost.live(BlipPlansView(), width: 1000, height: 760)
        defer { r.close() }
        let ids = AX.identifiers(r.host)
        XCTAssertTrue(ids.isSuperset(of: ["SuiteShowcaseHeadline", "SuiteShowcaseRestore", "SuiteShowcaseTerms", "SuiteShowcasePrivacy",
                                          "SuiteShowcaseBuy", "ProManageSubscription"]), "\(ids)")
    }
    #endif

    func testLockedControlsAskForTheSheet() async {
        pro.set(nil)
        for view in [AnyView(ProLockedRow(text: "Drive health is part of Blip Pro.")),
                     AnyView(LineTestWindowView(model: LineQualityModel(defaults: Fixtures.scratchDefaults("pro-line"))))] {
            let r = await ViewHost.live(view, width: 560)
            let asked = expectation(forNotification: ProAccess.showSheetNotification, object: nil)
            AX.press("ProLockedRow", in: r.host)
            await fulfillment(of: [asked], timeout: 5)
            r.close()
        }
    }

    func testMigrationSheetListsEveryFeatureAndReportsTheChoice() async {
        var unlocked = 0, turnedOff = 0
        let all = await ViewHost.live(ProMigrationView(features: ProFeature.allCases,
                                                   onUnlock: { unlocked += 1 }, onTurnOff: { turnedOff += 1 }),
                                  width: 460, height: 700)
        defer { all.close() }
        let one = ViewHost.smoke(ProMigrationView(features: [.keepAwake], onUnlock: {}, onTurnOff: {}), width: 460)
        XCTAssertGreaterThan(all.fitting.height, one.height, "one line per feature in use")
        AX.press("ProMigrationUnlock", in: all.host)
        AX.press("ProMigrationTurnOff", in: all.host)
        await waitUntil("both buttons") { unlocked == 1 && turnedOff == 1 }
        XCTAssertEqual(Set(ProFeature.allCases.map { "\(ProMigrationCopy.name($0))" }).count, ProFeature.allCases.count,
                       "every feature has its own name")
    }

    func testShortcutsOffersItsPhrases() {
        XCTAssertEqual(BlipAppShortcuts.appShortcuts.count, 7)
        XCTAssertEqual(BlipAppShortcuts.shortcutTileColor, .teal)
    }

    func testDemoSnapshotIsFictionalAndComplete() {
        let monitor = SystemMonitor()
        monitor.loadDemoData()
        XCTAssertEqual(monitor.snapshot.cpu.coreUsages.count, monitor.snapshot.cpu.logicalCores)
        XCTAssertEqual(monitor.snapshot.network.wanAddress, "—", "no public address in store screenshots")
        XCTAssertEqual(monitor.snapshot.network.macAddress, "—")
        XCTAssertTrue(monitor.snapshot.topProcessesByCPU.isEmpty, "no real process names")
        XCTAssertEqual(monitor.snapshot.memory.used + monitor.snapshot.memory.free, monitor.snapshot.memory.total)
        for history in [monitor.cpuHistory, monitor.memoryHistory, monitor.gpuHistory, monitor.diskReadHistory,
                        monitor.diskWriteHistory, monitor.netDownHistory, monitor.netUpHistory] {
            XCTAssertEqual(history.values.count, 60)
            XCTAssertTrue(history.values.allSatisfy { $0 >= 0 })
        }
        XCTAssertTrue(monitor.recommendations.isEmpty)
        XCTAssertNil(BlipScreenshotMode.section, "no scene requested means the overview")
        XCTAssertNil(BlipScreenshotMode.expandedSection)
    }
}
