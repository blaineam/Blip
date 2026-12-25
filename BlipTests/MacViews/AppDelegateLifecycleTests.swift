import XCTest
import SwiftUI
import AppKit
@testable import Blip

/// The menu-bar app itself: status item, popover, hover and pinned panels, the windows it opens,
/// what it does when the Pro entitlement changes, and the services it gives Shortcuts.
///
/// Runs inside the QA guest only. Nothing here starts the live monitor, so no hardware or network
/// is polled; Keep Awake uses mock power and extras backends, and preferences are restored.
@MainActor
final class AppDelegateLifecycleTests: XCTestCase {
    private var delegate: AppDelegate!
    private var prefs: DefaultsSnapshot!
    private var pro: ProState!
    private var savedAssertions: (any PowerAssertionBackend)!
    private var savedExtras: (any KeepAwakeExtrasBackend)?
    private var savedPolicy: NSApplication.ActivationPolicy = .accessory
    private var savedMenu: NSMenu?
    private var windowsBefore: Set<ObjectIdentifier> = []

    private var savedMetricSource: (any MetricSource)?
    private var savedTraceControl: TracerouteControl?
    private var savedOpenTrace: (@MainActor (String?) -> Void)?
    private var savedNetRunner: (@MainActor (SpeedTestServer) async throws -> NetSpeedResult)?
    private var savedDiskRunner: (@MainActor (DiskBenchmark.Size, String) async throws -> DiskSpeedResult)!
    private var savedBenchRunner: (@MainActor (BenchProfile) async -> BenchResult?)!

    override func setUp() async throws {
        prefs = DefaultsSnapshot()
        pro = ProState()
        AX.enable()
        savedPolicy = NSApp.activationPolicy()
        savedMenu = NSApp.mainMenu
        windowsBefore = Set(NSApp.windows.map(ObjectIdentifier.init))
        savedAssertions = KeepAwake.shared.assertions
        savedExtras = KeepAwake.shared.extrasBackend
        KeepAwake.shared.assertions = MockPowerAssertions()
        KeepAwake.shared.extrasBackend = MockExtras()
        savedMetricSource = AppIntentsEnvironment.metricSource
        savedTraceControl = AppIntentsEnvironment.tracerouteControl
        savedOpenTrace = AppIntentsEnvironment.openTracerouteWindow
        savedNetRunner = AppIntentsEnvironment.networkSpeedRunner
        savedDiskRunner = AppIntentsEnvironment.diskSpeedRunner
        savedBenchRunner = AppIntentsEnvironment.benchRunner

        for key in ["popoverPinned", "pinnedDetailPanels", "netSpeedAutoRun", "diskSpeedAutoRun",
                    "accentColorOverride", "diskSpeedTestBookmark", "blip.pro.migrationHandled",
                    KeepAwake.Keys.lidClosed, KeepAwake.Keys.jiggle, "traceExpanded"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(false, forKey: "geoipAutoUpdate")
        UserDefaults.standard.set(DetailPanelStyle.beside.rawValue, forKey: DetailPanelStyle.key)
        pro.set(.store)
        delegate = AppDelegate()
        delegate.monitor.snapshot = Fixtures.snapshot()
    }

    override func tearDown() async throws {
        KeepAwake.shared.stop()
        delegate.netSpeedTester.autoRun = false
        delegate.diskSpeedTester.autoRun = false
        // Let go of the popover's SwiftUI host too, so a closed popover cannot keep laying
        // itself out under later tests.
        delegate.popover?.animates = false
        delegate.popover?.close()
        delegate.popover?.contentViewController = nil
        for pinned in delegate.pinnedPanels.values { pinned.panel.orderOut(nil) }
        delegate.detailPanel?.orderOut(nil)
        for window in NSApp.windows where !windowsBefore.contains(ObjectIdentifier(window)) && window.identifier != nil {
            window.delegate = nil
            window.close()
        }
        if let item = delegate.statusItem { NSStatusBar.system.removeStatusItem(item) }
        if let monitor = delegate.eventMonitor { NSEvent.removeMonitor(monitor) }
        delegate = nil
        KeepAwake.shared.assertions = savedAssertions
        KeepAwake.shared.extrasBackend = savedExtras
        AppIntentsEnvironment.metricSource = savedMetricSource
        AppIntentsEnvironment.tracerouteControl = savedTraceControl
        AppIntentsEnvironment.openTracerouteWindow = savedOpenTrace
        AppIntentsEnvironment.networkSpeedRunner = savedNetRunner
        AppIntentsEnvironment.diskSpeedRunner = savedDiskRunner
        AppIntentsEnvironment.benchRunner = savedBenchRunner
        NSApp.mainMenu = savedMenu
        NSApp.setActivationPolicy(savedPolicy)
        pro.restore()
        prefs.restore()
        AX.enable(false)
    }

    private func buildMenuBar() {
        delegate.setupStatusItem()
        delegate.setupPopover()
        delegate.setupDetailPanel()
    }

    /// A transient popover closes itself at once in a test host that is not the active app, so
    /// tests that need it to stay up pin it first.
    private func showPopover() async {
        UserDefaults.standard.set(true, forKey: "popoverPinned")
        // A new status item takes a moment to get its place in the menu bar, and until it has
        // one a show is dropped; so ask again rather than guess how long the guest needs.
        for _ in 0..<10 where !delegate.popover.isShown {
            await settle(600)
            if !delegate.popover.isShown { delegate.togglePopover() }
        }
        await waitUntil("the popover") { delegate.popover.isShown }
    }

    private func window(_ identifier: String) -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == identifier && $0.isVisible }
    }

    // MARK: Popover

    func testStatusItemClickOpensAndClosesThePopover() async {
        buildMenuBar()
        XCTAssertNotNil(delegate.statusItem.button?.subviews.first, "the live readout sits in the button")
        XCTAssertEqual(delegate.popover.behavior, .transient)
        await showPopover()
        XCTAssertEqual(delegate.popover.behavior, .applicationDefined, "a pin made elsewhere applies on the next show")
        delegate.togglePopover()
        await waitUntil("the popover to close") { !delegate.popover.isShown }
    }

    func testPinnedPopoverStaysAndReopensAtLaunch() async {
        UserDefaults.standard.set(true, forKey: "popoverPinned")
        buildMenuBar()
        XCTAssertEqual(delegate.popover.behavior, .applicationDefined)
        delegate.restorePinnedPopover()
        await waitUntil("the restored popover") { delegate.popover.isShown }
        delegate.setPinned(false)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "popoverPinned"))
        XCTAssertEqual(delegate.popover.behavior, .transient)
        delegate.setPinned(true)
        XCTAssertEqual(delegate.popover.behavior, .applicationDefined)
    }

    // MARK: Hover panels

    func testHoveringEverySectionShowsItsPanelBesideThePopover() async throws {
        buildMenuBar()
        delegate.setupLiveRefresh()
        await showPopover()
        let popoverWindow = try XCTUnwrap(delegate.popover.contentViewController?.view.window)
        for section in PopoverSection.allCases {
            delegate.handleSectionHover(section)
            await settle(150)
            let panel = try XCTUnwrap(delegate.detailPanel)
            XCTAssertEqual(delegate.currentSection, section)
            XCTAssertTrue(panel.isVisible, "\(section)")
            XCTAssertEqual(panel.frame.width, 260, accuracy: 0.5, "\(section)")
            XCTAssertGreaterThan(panel.frame.height, 40, "\(section)")
            XCTAssertLessThanOrEqual(panel.frame.maxX, popoverWindow.frame.minX, "\(section) sits left of the popover")
        }
        // A new sample re-renders the panel that is up.
        delegate.monitor.snapshot.cpu.totalUsage = 77
        await settle()
        XCTAssertTrue(delegate.detailPanel?.isVisible == true)

        UserDefaults.standard.set(true, forKey: "traceExpanded")
        delegate.monitor.pendingKillPID = 4242
        delegate.handleSectionHover(nil)
        XCTAssertNotNil(delegate.dismissWorkItem, "dismissal waits so the pointer can reach the panel")
        await waitUntil("the panel to dismiss") { delegate.detailPanel?.isVisible == false }
        XCTAssertNil(delegate.currentSection)
        XCTAssertNil(delegate.monitor.pendingKillPID)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "traceExpanded"))
    }

    func testInlineStyleNeverOpensTheSidePanel() async {
        buildMenuBar()
        await showPopover()
        delegate.handleSectionHover(.cpu)
        await waitUntil("the hover panel") { delegate.detailPanel?.isVisible == true }
        UserDefaults.standard.set(DetailPanelStyle.inline.rawValue, forKey: DetailPanelStyle.key)
        delegate.handleSectionHover(.memory)
        XCTAssertFalse(delegate.detailPanel?.isVisible == true)
    }

    func testProcessHoverFreezesRefreshAndDisarmsTheKillOnLeave() {
        delegate.setProcessHover(true)
        XCTAssertTrue(delegate.processListFrozen)
        delegate.monitor.pendingKillPID = 99
        delegate.setProcessHover(false)
        XCTAssertFalse(delegate.processListFrozen)
        XCTAssertNil(delegate.monitor.pendingKillPID)
    }

    func testAShareInFlightKeepsThePanelAndPopoverUp() async {
        buildMenuBar()
        delegate.setupEventMonitor()
        await showPopover()
        delegate.handleSectionHover(.bench)
        NotificationCenter.default.post(name: .blipShareHoldBegan, object: nil)
        XCTAssertEqual(delegate.popover.behavior, .applicationDefined)
        delegate.handleSectionHover(nil)
        await settle(600)
        XCTAssertTrue(delegate.detailPanel?.isVisible == true, "hover-out is ignored while sharing")
        NotificationCenter.default.post(name: .blipShareHoldEnded, object: nil)
        XCTAssertEqual(delegate.popover.behavior, .applicationDefined, "a pinned popover stays pinned")
        UserDefaults.standard.set(false, forKey: "popoverPinned")
        NotificationCenter.default.post(name: .blipShareHoldEnded, object: nil)
        XCTAssertEqual(delegate.popover.behavior, .transient)
    }

    // MARK: Pinned panels

    func testPinnedPanelsSurviveRelaunchWhereTheyWereLeft() async throws {
        buildMenuBar()
        delegate.setupLiveRefresh()
        await showPopover()
        delegate.handleSectionHover(.cpu)
        await waitUntil("the hover panel") { delegate.detailPanel?.isVisible == true }
        delegate.togglePanelPin(.cpu)
        let pinned = try XCTUnwrap(delegate.pinnedPanels[.cpu]).panel
        XCTAssertTrue(pinned.isVisible)
        XCTAssertEqual(pinned.level, .floating)
        XCTAssertFalse(delegate.detailPanel?.isVisible == true, "the hover copy gives way to the pinned one")
        delegate.handleSectionHover(.cpu)
        XCTAssertFalse(delegate.detailPanel?.isVisible == true, "no second copy while pinned")
        delegate.pinPanel(.cpu, topLeft: nil)
        XCTAssertTrue(delegate.pinnedPanels[.cpu]?.panel === pinned, "pinning twice keeps one window")

        // Beside the popover, and then the default spot, for sections with no hover panel up.
        delegate.togglePanelPin(.memory)
        delegate.popover.close()
        await settle()
        delegate.togglePanelPin(.disk)
        XCTAssertEqual(Set(delegate.pinnedPanels.keys), [.cpu, .memory, .disk])

        pinned.setFrameTopLeftPoint(NSPoint(x: 200, y: 600))
        await settle()
        var saved = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: "pinnedDetailPanels") as? [String: String])
        XCTAssertEqual(saved["cpu"], "200,600")

        // Fresh data re-renders pinned windows and leaves their top edge where it was.
        delegate.monitor.snapshot.disk.volumes = []
        await settle()
        XCTAssertEqual(pinned.frame.maxY, 600, accuracy: 1)

        delegate.togglePanelPin(.memory)
        delegate.togglePanelPin(.disk)
        saved = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: "pinnedDetailPanels") as? [String: String])
        XCTAssertEqual(Set(saved.keys), ["cpu"])

        // Relaunch: restore, ignoring an unknown section and a position on a missing display.
        saved["nonsense"] = "1,1"
        saved["gpu"] = "-90000,-90000"
        pinned.orderOut(nil)
        UserDefaults.standard.set(saved, forKey: "pinnedDetailPanels")
        let next = AppDelegate()
        next.setupPopover()
        next.setupDetailPanel()
        next.restorePinnedPanels()
        defer { next.pinnedPanels.values.forEach { $0.panel.orderOut(nil) } }
        XCTAssertEqual(Set(next.pinnedPanels.keys), [.cpu, .gpu])
        let restored = try XCTUnwrap(next.pinnedPanels[.cpu]).panel.frame
        XCTAssertEqual(restored.minX, 200, accuracy: 1)
        XCTAssertEqual(restored.maxY, 600, accuracy: 1)
        XCTAssertGreaterThan(try XCTUnwrap(next.pinnedPanels[.gpu]).panel.frame.minX, -1000)
    }

    // MARK: Windows

    func testSettingsOpensOneWindowAndDropsTheDockIconWhenClosed() async throws {
        buildMenuBar()
        delegate.openSettings()
        let first = try XCTUnwrap(window("blip-settings"))
        XCTAssertEqual(NSApp.activationPolicy(), .regular)
        delegate.openSettings()
        XCTAssertTrue(delegate.settingsWindow === first, "an open window is reused")
        first.close()
        await waitUntil("the Dock icon to drop") { NSApp.activationPolicy() == .accessory }
        delegate.openSettings()
        XCTAssertTrue(delegate.settingsWindow === first, "a closed window is reused too")
        XCTAssertTrue(first.isVisible)
    }

    func testALockedControlOpensSettingsOnTheProTab() async {
        buildMenuBar()
        delegate.installProSheetObserver()
        delegate.installProSheetObserver()
        NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
        await waitUntil("Settings") { window("blip-settings") != nil }
    }

    func testTracerouteAndCableTestWindowsAreReused() async throws {
        buildMenuBar()
        delegate.openTracerouteWindow()
        let trace = try XCTUnwrap(window("blip-traceroute"))
        delegate.openTracerouteWindow()
        XCTAssertTrue(delegate.tracerouteWindow === trace)
        delegate.openLineTestWindow()
        let line = try XCTUnwrap(window("blip-linetest"))
        delegate.openLineTestWindow()
        XCTAssertTrue(delegate.lineTestWindow === line)
        line.close()
        trace.close()
        await waitUntil("the Dock icon to drop") { NSApp.activationPolicy() == .accessory }
    }

    func testLockedWindowRequestsAskForProInstead() {
        pro.set(nil)
        buildMenuBar()
        let asked = expectation(forNotification: ProAccess.showSheetNotification, object: nil)
        asked.expectedFulfillmentCount = 2
        delegate.openTracerouteWindow()
        delegate.openLineTestWindow()
        wait(for: [asked], timeout: 1)
        XCTAssertNil(delegate.tracerouteWindow)
        XCTAssertNil(delegate.lineTestWindow)
    }

    func testSettingsMenuItemsAreRetargetedAndStayThatWay() async throws {
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        XCTAssertTrue(AppDelegate.shared === delegate)
        XCTAssertNil(delegate.statusItem, "the unit-test host builds no menu-bar UI")

        NSApp.mainMenu = nil
        XCTAssertFalse(delegate.retargetSettingsMenuItem())
        delegate.installSettingsMenuOverride()   // no menu yet: retries on later turns

        let appMenu = NSMenu(title: "Blip")
        let comma = appMenu.addItem(withTitle: "Settings…", action: NSSelectorFromString("menuAction:"), keyEquivalent: ",")
        let legacy = appMenu.addItem(withTitle: "Preferences…", action: NSSelectorFromString("showPreferencesWindow:"), keyEquivalent: "")
        let other = appMenu.addItem(withTitle: "Quit", action: NSSelectorFromString("terminate:"), keyEquivalent: "q")
        let main = NSMenu()
        let root = main.addItem(withTitle: "Blip", action: nil, keyEquivalent: "")
        main.setSubmenu(appMenu, for: root)
        NSApp.mainMenu = main
        delegate.installSettingsMenuOverride()
        XCTAssertTrue(comma.target === delegate)
        XCTAssertTrue(legacy.target === delegate)
        XCTAssertFalse(other.target === delegate)

        // A menu rebuild that restores the scene's target is undone.
        comma.target = nil
        await waitUntil("the retarget") { comma.target === delegate }

        buildMenuBar()
        let action = try XCTUnwrap(comma.action)
        NSApp.sendAction(action, to: comma.target, from: comma)
        await waitUntil("Settings") { window("blip-settings") != nil }
    }

    // MARK: Entitlement

    private func seedScheduledTests() {
        UserDefaults.standard.set("selfhosted", forKey: "speedTestServerKind")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "speedTestOpenSpeedTestURL")
        UserDefaults.standard.set(true, forKey: "netSpeedAutoRun")
        UserDefaults.standard.set(17, forKey: "netSpeedInterval")
        UserDefaults.standard.set(true, forKey: "diskSpeedAutoRun")
        UserDefaults.standard.set(9, forKey: "diskSpeedInterval")
    }

    func testProOwnersGetTheirScheduledTestsBackAtLaunchWithoutAnImmediateRun() {
        seedScheduledTests()
        delegate.applyEntitlementAtLaunch()
        XCTAssertTrue(delegate.netSpeedTester.autoRun)
        XCTAssertEqual(delegate.netSpeedTester.intervalMinutes, 17)
        XCTAssertEqual(delegate.netSpeedTester.server, .openSpeedTest(baseURL: "http://127.0.0.1:9"))
        XCTAssertFalse(delegate.netSpeedTester.isRunning)
        XCTAssertTrue(delegate.diskSpeedTester.autoRun)
        XCTAssertEqual(delegate.diskSpeedTester.intervalMinutes, 9)
        XCTAssertFalse(delegate.diskSpeedTester.isRunning)
        XCTAssertNil(delegate.migrationWindow)

        // Losing Pro while running stops the timers and releases Keep Awake.
        KeepAwake.shared.start(.indefinitely)
        XCTAssertTrue(KeepAwake.shared.isActive)
        pro.set(nil)
        delegate.enforceEntitlement()
        XCTAssertFalse(delegate.netSpeedTester.autoRun)
        XCTAssertFalse(delegate.diskSpeedTester.autoRun)
        XCTAssertFalse(KeepAwake.shared.isActive)
    }

    func testAFreeUserWithProSettingsIsToldOnceAndCanTurnThemOff() async throws {
        pro.set(nil)
        seedScheduledTests()
        UserDefaults.standard.set("MENU_BAR", forKey: "accentColorOverride")
        delegate.applyEntitlementAtLaunch()
        XCTAssertFalse(delegate.netSpeedTester.autoRun, "nothing scheduled resumes while locked")
        let sheet = try XCTUnwrap(window("blip-pro-migration"))
        delegate.presentMigrationIfNeeded()
        XCTAssertTrue(delegate.migrationWindow === sheet, "one sheet, brought forward again")
        await settle()
        let content = try XCTUnwrap(sheet.contentView)
        AX.press("ProMigrationTurnOff", in: content)
        await waitUntil("the sheet to close") { !sheet.isVisible }
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "netSpeedAutoRun"))
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "diskSpeedAutoRun"))
        XCTAssertEqual(UserDefaults.standard.string(forKey: "accentColorOverride"), "")
        XCTAssertNil(ProMigrationMac().promptFeatures(isPro: false), "asked once")
    }

    func testTurningOffLiveProFeaturesStopsThem() {
        delegate.netSpeedTester.resumeAutoRun(every: 30)
        delegate.diskSpeedTester.resumeAutoRun(every: 30)
        KeepAwake.shared.start(.indefinitely)
        delegate.turnOffProFeatures([.scheduledTests, .externalDisks, .keepAwake])
        XCTAssertFalse(delegate.netSpeedTester.autoRun)
        XCTAssertFalse(delegate.diskSpeedTester.autoRun)
        XCTAssertEqual(delegate.diskSpeedTester.locationLabel, "Boot volume")
        XCTAssertFalse(KeepAwake.shared.isActive)
    }

    #if APPSTORE
    func testUnlockOnTheMigrationSheetAsksForThePurchaseScreen() async throws {
        pro.set(nil)
        delegate.showMigrationWindow(features: [.keepAwake])
        await settle()
        let sheet = try XCTUnwrap(delegate.migrationWindow)
        let asked = expectation(forNotification: ProAccess.showSheetNotification, object: nil)
        AX.press("ProMigrationUnlock", in: try XCTUnwrap(sheet.contentView))
        await fulfillment(of: [asked], timeout: 5)
        XCTAssertFalse(sheet.isVisible)
        XCTAssertFalse(ProMigrationMac().isHandled, "it returns next launch until they choose")
    }
    #endif

    // MARK: Keep Awake and quit

    func testQuittingReleasesKeepAwake() {
        delegate.setupKeepAwake()
        KeepAwake.shared.extrasBackend = MockExtras()
        KeepAwake.shared.start(.indefinitely)
        delegate.monitor.snapshot.battery.level = 50
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        XCTAssertFalse(KeepAwake.shared.isActive)
    }

    // MARK: Shortcuts services

    func testAppIntentServicesUseTheLiveMonitorAndTesters() async throws {
        buildMenuBar()
        delegate.installAppIntentServices()
        XCTAssertTrue(AppIntentsEnvironment.metricSource === delegate.monitor)

        let open = try XCTUnwrap(AppIntentsEnvironment.openTracerouteWindow)
        open("192.0.2.7")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "tracerouteTarget"), "192.0.2.7")
        XCTAssertNotNil(window("blip-traceroute"))

        let control = try XCTUnwrap(AppIntentsEnvironment.tracerouteControl)
        await control.stop()
        let idle = await control.poll()
        XCTAssertFalse(idle.running)

        let server = try LoopbackHTTPServer(mode: .speedTest(downloadBytes: 2_000_000))
        defer { server.stop() }
        delegate.netSpeedTester.phaseDuration = 1.2
        delegate.netSpeedTester.warmup = 0.3
        delegate.netSpeedTester.latencyHost = "127.0.0.1"
        let runner = try XCTUnwrap(AppIntentsEnvironment.networkSpeedRunner)
        let result = try await runner(.openSpeedTest(baseURL: "http://127.0.0.1:\(server.port)"))
        XCTAssertGreaterThan(result.downMbps, 0)
        XCTAssertEqual(delegate.netSpeedTester.history.last?.id, result.id, "the panel sees the intent's run")

        delegate.diskSpeedTester.start()
        defer { delegate.diskSpeedTester.cancel() }
        do {
            _ = try await AppIntentsEnvironment.diskSpeedRunner(DiskBenchmark.Size.small, "/")
            XCTFail("a second disk test must be refused")
        } catch let error as SpeedTestRunFailure {
            XCTAssertTrue(error.message.contains("already running"))
        }
    }

    // MARK: Traceroute seam

    func testTracerouteSeamRespectsTheEntitlement() async {
        pro.set(nil)
        await delegate.traceStart("127.0.0.1")
        let locked = await delegate.tracePoll()
        XCTAssertFalse(locked.running)

        pro.set(.store)
        await delegate.traceStart("127.0.0.1")
        let started = await delegate.tracePoll()
        #if APPSTORE
        XCTAssertFalse(started.running, "the sandboxed build traces through the helper, which is absent")
        #else
        XCTAssertTrue(started.running)
        #endif
        await delegate.traceStop()
        let stopped = await delegate.tracePoll()
        XCTAssertFalse(stopped.running)
    }

    #if DEBUG
    func testUITestModeShowsTheDemoWindow() throws {
        delegate.startUITestMode()
        let shown = try XCTUnwrap(delegate.uiTestWindow)
        XCTAssertTrue(shown.isVisible)
        XCTAssertEqual(shown.identifier?.rawValue, "blip-uitest-popover")
        XCTAssertEqual(delegate.monitor.snapshot.cpu.totalUsage, 31, "fictional fixtures, not this Mac")
        XCTAssertEqual(delegate.monitor.snapshot.gpu.utilization, 18)
        XCTAssertNotNil(delegate.statusItem)
        XCTAssertNotNil(delegate.popover)
    }
    #endif
}
