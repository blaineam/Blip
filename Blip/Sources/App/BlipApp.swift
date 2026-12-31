import SwiftUI
import AppKit
import Combine
import MillerKit

@main
struct BlipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // The only scene. Blip is LSUIElement, and in an accessory app a
        // SwiftUI `Window` scene is NOT created on demand — it materialises at
        // launch and stays in the window list for the app's lifetime. A
        // "Support Blip" Window scene used to live here and shipped exactly
        // that: a second Settings-lookalike nobody opened and nobody could
        // permanently close. Don't add another scene here.
        //
        // The Settings scene earns its keep by making AppKit install the ⌘,
        // "Settings…" item in the app menu — but the scene is NOT the
        // destination. AppDelegate retargets that menu item at
        // openSettings(), the same route the popover's gear and support rows
        // take, so every entry point lands on one window built with the live
        // helperClient and monitor. This content is the belt-and-braces path
        // if the retarget ever misses; it resolves the same live services at
        // render time instead of the old `helperClient: nil`.
        Settings {
            SettingsSceneContent()
        }
        .windowResizability(.contentSize)
    }
}

/// Fallback body for the `Settings` scene. Resolves the live services when the
/// view is actually rendered, so it can never show the "Not connected forever,
/// dead Reset button" Settings that a statically-nil helperClient produced.
private struct SettingsSceneContent: View {
    var body: some View {
        let monitor = AppDelegate.shared?.monitor
        SettingsView(helperClient: monitor?.helperClient, monitor: monitor)
    }
}

// MARK: - App Delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    /// The live delegate, so the `Settings` scene's fallback content can reach
    /// the same monitor the popover and the real Settings window use.
    private(set) static weak var shared: AppDelegate?

    private(set) var statusItem: NSStatusItem!
    private(set) var popover: NSPopover!
    // Members below are internal rather than private where BlipTests drives the menu-bar
    // lifecycle directly (`applicationDidFinishLaunching` returns early under XCTest).
    let monitor = SystemMonitor()
    // Persistent test engines so results/history survive a detail panel being
    // dismissed and reopened, and so interval runs continue while panels are closed.
    let netSpeedTester = SpeedTester()
    let diskSpeedTester = DiskSpeedTester()
    /// Blip Bench. The thermal box is refreshed from the monitor's own 2 s snapshot tick, so the
    /// sustained phase reads real SMC temps/fans without touching main-actor state off-thread.
    let benchThermalBox = LatestThermalBox()
    private(set) lazy var benchEngine = BenchEngine(thermal: benchThermalBox)

    func wireBench() {
        monitor.onThermalSample = { [benchThermalBox] temp, rpm in
            benchThermalBox.update(temperatureC: temp, fanRPM: rpm)
        }
        // Intent runs flow through the SHARED engine so they land in the panel history and
        // respect "one benchmark at a time" — mirrors how the disk intent wraps its tester.
        AppIntentsEnvironment.benchRunner = { [weak self] profile in
            guard let self else { return nil }
            return await self.benchEngine.runAwaiting(profile: profile)
        }
    }
    private(set) var hostingView: NSHostingView<StatusItemView>?
    private(set) var eventMonitor: Any?
    private(set) var detailPanel: NSPanel?
    private(set) var detailHostingView: NSHostingView<AnyView>?
    private(set) var currentSection: PopoverSection?
    private(set) var settingsWindow: NSWindow?
    private(set) var tracerouteWindow: NSWindow?
    private(set) var lineTestWindow: NSWindow?
    /// Shared by the Network panel section and the Cable Speed Test window.
    let lineTestModel = LineQualityModel()
    private(set) var screenshotWindow: NSWindow?
    private(set) var dismissWorkItem: DispatchWorkItem?
    private var appMenuObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    /// When true, the detail panel stops refreshing — used while the pointer is over
    /// the process list so rows don't reshuffle and the two-click kill state survives.
    private(set) var processListFrozen = false
    /// Detail panels torn off into their own floating windows, by section.
    private(set) var pinnedPanels: [PopoverSection: PinnedPanel] = [:]

    struct PinnedPanel {
        let panel: NSPanel
        let host: NSHostingView<AnyView>
        let moveObserver: NSObjectProtocol
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        wireBench()
        Self.shared = self
        // Blip Pro: the Cable Speed Test model refuses to start while locked, whoever asks.
        lineTestModel.isAllowed = { ProCache.allows(.cableSpeedTest) }

        // Unit tests host this app: skip the menu-bar UI, monitors, and timers
        // entirely so tests stay deterministic and fast. Tests install their
        // own mocked seams via AppIntentsEnvironment.
        if Foundation.ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || Foundation.ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil {
            return
        }

        #if DEBUG
        // UI tests (BlipUITests → BlipUITestHost): deterministic fixtures, no polling,
        // no helper, stubbed runners. See BlipUITestSupport.swift.
        if UITestMode.isActive {
            startUITestMode()
            return
        }
        #endif

        // Make the live services available to App Intents (Shortcuts) in every
        // mode — installed first so an intent arriving right after a cold
        // Shortcut-triggered launch finds them.
        installAppIntentServices()

        // Screenshot automation: inject fictional demo data, then run the REAL
        // menu-bar UI (status item + popover) and pin the popover open so a
        // full-screen capture shows the authentic menu-bar app. No real
        // monitoring, no helper.
        if BlipScreenshotMode.isActive {
            // Marketing captures show the full app, not the free one: seed the entitlement
            // cache before anything reads it (the capture build has its own container).
            ProCache.write(.store)
            monitor.loadDemoData()
            setupStatusItem()
            setupPopover()
            setupDetailPanel()
            popover.behavior = .applicationDefined   // don't auto-dismiss
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                if let button = statusItem.button {
                    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                }
                // Section scenes also reveal that detail panel beside the popover.
                if let section = BlipScreenshotMode.section {
                    showDetailPanel(for: section)
                }
            }
            return
        }
        setupStatusItem()
        setupPopover()
        setupDetailPanel()
        setupEventMonitor()
        setupLiveRefresh()
        setupKeepAwake()
        installSettingsMenuOverride()
        monitor.start()
        restorePinnedPopover()
        restorePinnedPanels()

        // Once per cold launch (§4.6: "Launch: once per cold launch"). This
        // used to hang off the Settings scene's .task, which only ran when
        // Settings was opened — so the launch gate for the review ask barely
        // advanced. RatingManager keeps its state in UserDefaults, so this
        // instance and the one on the disk detail panel read the same counters.
        RatingManager(gates: .utility).recordLaunch()

        // Blip Pro: once the entitlement is known (not on a stale cache), release what is now
        // locked, resume the interval tests when scheduled tests are allowed, and tell anyone
        // still using a Pro feature once. Someone who bought Blip while it was paid already holds Pro.
        ProStore.shared.start()
        Task { @MainActor in
            await ProStore.shared.refresh()
            self.applyEntitlementAtLaunch()
        }
        installProSheetObserver()
        // Losing Pro while running (a refund, a restore that finds nothing) releases Keep Awake and stops the timers.
        proSourceObserver = ProStore.shared.$source
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.enforceEntitlement() }
            }
    }

    /// A locked control anywhere posts `ProAccess.showSheetNotification`; this opens Settings on the Pro tab.
    func installProSheetObserver() {
        guard proSheetObserver == nil else { return }
        proSheetObserver = NotificationCenter.default.addObserver(forName: ProAccess.showSheetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                SettingsView.pendingTab = SettingsView.proTab
                #if APPSTORE
                ProSheet.plansRequested = true
                #endif
                self?.openSettings()
                NotificationCenter.default.post(name: SettingsView.selectProTabNotification, object: nil)
            }
        }
    }

    private var proSourceObserver: AnyCancellable?
    private(set) var migrationWindow: NSWindow?

    /// Stops what the entitlement no longer covers: Keep Awake, and interval tests.
    func enforceEntitlement() {
        KeepAwake.shared.enforceEntitlement()
        if !ProCache.allows(.scheduledTests) {
            netSpeedTester.autoRun = false
            diskSpeedTester.autoRun = false
        }
    }

    /// Runs once per launch after `ProStore.refresh()`.
    func applyEntitlementAtLaunch() {
        // Keep Awake running without the entitlement is released. The helper's lid-closed
        // recovery (setupKeepAwake) is unaffected.
        KeepAwake.shared.enforceEntitlement()

        // Resume persisted interval speed/disk tests so they keep running across restarts without
        // needing to open a detail panel first (timers only, no immediate run). Scheduled tests are
        // Blip Pro, so nothing resumes while locked.
        if ProCache.allows(.scheduledTests) {
            let defaults = UserDefaults.standard
            // Interval auto-run only applies to a self-hosted server (never the public widget).
            if defaults.string(forKey: "speedTestServerKind") == "selfhosted" {
                netSpeedTester.server = .openSpeedTest(baseURL: defaults.string(forKey: "speedTestOpenSpeedTestURL") ?? "")
                if defaults.bool(forKey: "netSpeedAutoRun") {
                    netSpeedTester.resumeAutoRun(every: defaults.object(forKey: "netSpeedInterval") as? Int ?? 15)
                }
            }
            if defaults.bool(forKey: "diskSpeedAutoRun") {
                diskSpeedTester.resumeAutoRun(every: defaults.object(forKey: "diskSpeedInterval") as? Int ?? 5)
            }
        }

        // If the optional traceroute-map database is installed and auto-update is on,
        // quietly check (throttled to once a day) for a newer monthly DB-IP release. The
        // location database belongs to traceroute, which is Blip Pro.
        if ProCache.allows(.traceroute) {
            GeoIPDatabase.shared.runAutoUpdateCheck()
        }

        presentMigrationIfNeeded()
    }

    // MARK: - Pro migration (someone is using a feature that is now Pro)

    func presentMigrationIfNeeded() {
        let migration = ProMigrationMac()
        guard let features = migration.promptFeatures(isPro: ProStore.shared.isPro,
                                                      keepAwakeActive: KeepAwake.shared.isActive) else { return }
        showMigrationWindow(features: features)
    }

    func showMigrationWindow(features: [ProFeature]) {
        if let existing = migrationWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = ProMigrationView(
            features: features,
            onUnlock: { [weak self] in
                // Leaves the "handled" flag unset: the sheet returns next launch until they choose.
                self?.migrationWindow?.close()
                if ProBuild.isFreeOnlyBuild {
                    NSWorkspace.shared.open(ProBuild.appStoreURL)
                } else {
                    NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
                }
            },
            onTurnOff: { [weak self] in
                self?.turnOffProFeatures(features)
                self?.migrationWindow?.close()
            }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Blip Pro", comment: "Title of the window that lists features that are now part of Blip Pro")
        window.identifier = NSUserInterfaceItemIdentifier("blip-pro-migration")
        window.styleMask = [.titled, .closable]
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        migrationWindow = window
        window.makeKeyAndOrderFront(nil)
        showDockIconForWindows()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// "Turn Off Pro Features": the preferences change in `ProMigrationMac`; the live objects follow.
    func turnOffProFeatures(_ features: [ProFeature]) {
        ProMigrationMac().turnOff(features)
        if features.contains(.scheduledTests) {
            netSpeedTester.autoRun = false
            diskSpeedTester.autoRun = false
        }
        if features.contains(.externalDisks) { diskSpeedTester.useBootVolume() }
        if features.contains(.keepAwake) { KeepAwake.shared.stop() }
    }

    /// Installs the real monitor/testers behind the App Intents seams so
    /// Shortcuts actions read live data and share results with the panels.
    func installAppIntentServices() {
        AppIntentsEnvironment.metricSource = monitor
        AppIntentsEnvironment.tracerouteControl = TracerouteControl(
            start: { [monitor] host in await monitor.startTraceroute(host: host) },
            stop: { [monitor] in await monitor.stopTraceroute() },
            poll: { [monitor] in await monitor.tracerouteHops() }
        )
        AppIntentsEnvironment.openTracerouteWindow = { [weak self] host in
            if let host { UserDefaults.standard.set(host, forKey: "tracerouteTarget") }
            self?.openTracerouteWindow()
        }
        AppIntentsEnvironment.networkSpeedRunner = { [netSpeedTester] server in
            try await netSpeedTester.runOnce(server: server)
        }
        AppIntentsEnvironment.diskSpeedRunner = { [diskSpeedTester] size, mountPoint in
            guard !diskSpeedTester.isRunning else {
                throw SpeedTestRunFailure(message: "A disk speed test is already running.")
            }
            let result = try await IntentDiskSpeedRunner.run(size: size, mountPoint: mountPoint)
            diskSpeedTester.record(result)
            return result
        }
    }

    #if DEBUG
    /// The window the UI tests drive: the real PopoverView (same callbacks as the menu-bar
    /// popover) hosted in an ordinary titled window, because a transient NSPopover hanging
    /// off an LSUIElement status item is not something XCUITest can reach reliably. The
    /// status item + popover are still installed so they can be exercised too.
    private(set) var uiTestWindow: NSWindow?

    func startUITestMode() {
        BlipUITestFixtures.resetDefaults()
        BlipUITestFixtures.seedBench()
        BlipUITestFixtures.load(into: monitor)
        NSAnimationContext.current.duration = 0
        NSApp.setActivationPolicy(.regular)
        setupStatusItem()
        setupPopover()
        setupDetailPanel()
        installSettingsMenuOverride()
        installProSheetObserver()
        // Settles the entitlement (the hermetic answer) so the panel's plans button shows its real state.
        Task { await ProStore.shared.refresh() }

        let hosting = NSHostingController(rootView: AnyView(
            makePopoverView(onHoverSection: nil)
                .transaction { $0.disablesAnimations = true; $0.animation = nil }))
        // Default sizing (min/max constraints from the SwiftUI content) — the popover's
        // .preferredContentSize option loops the window's update-constraints pass.
        let window = NSWindow(contentViewController: hosting)
        window.title = "Blip UI Test"
        window.identifier = NSUserInterfaceItemIdentifier("blip-uitest-popover")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.setFrameTopLeftPoint(NSPoint(x: 120, y: (NSScreen.main?.visibleFrame.maxY ?? 900) - 40))
        uiTestWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    #endif

    /// Traceroute session seam: the in-process runner (or helper), or the canned UI-test route.
    func traceStart(_ host: String) async {
        // Traceroute is Blip Pro (the monitor refuses too; this covers the UI-test stub).
        guard ProCache.allows(.traceroute) else { return }
        #if DEBUG
        if UITestMode.isActive { UITestTraceStub.shared.start(host: host); return }
        #endif
        await monitor.startTraceroute(host: host)
    }

    func traceStop() async {
        #if DEBUG
        if UITestMode.isActive { UITestTraceStub.shared.stop(); return }
        #endif
        await monitor.stopTraceroute()
    }

    func tracePoll() async -> (hops: [HelperTraceHop], running: Bool) {
        #if DEBUG
        if UITestMode.isActive { return UITestTraceStub.shared.snapshot() }
        #endif
        return await monitor.tracerouteHops()
    }

    /// Renders the requested scene (overview popover or a section detail panel)
    /// as a borderless card on a transparent window, sized to fit, for screenshots.
    func setupScreenshotWindow() {
        let cornerRadius: CGFloat = 20
        let inner: AnyView
        if let section = BlipScreenshotMode.section {
            inner = AnyView(detailContent(for: section).frame(width: 260).paintsPanelWash())
        } else {
            inner = AnyView(PopoverView(monitor: monitor, onHoverSection: nil, benchEngine: benchEngine, onOpenSettings: nil).frame(width: 260))
        }
        let card = inner
            .background(Color(white: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            .padding(2)
            .preferredColorScheme(.dark)

        let hosting = NSHostingView(rootView: card)
        let size = hosting.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .normal
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        screenshotWindow = window
    }

    func applicationWillTerminate(_ notification: Notification) {
        KeepAwake.shared.stop()
        #if !APPSTORE
        // Synchronous: the root loop sees the session file vanish and restores
        // lid-closed sleep even though the async stop above won't finish.
        LocalKeepAwakeExtras.host.stopAll()
        #endif
        monitor.stop()
        SMC.close()
    }

    // MARK: - Status Item

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let view = NSHostingView(rootView: StatusItemView(monitor: monitor))
        view.frame = NSRect(x: 0, y: 0, width: 60, height: 22)
        hostingView = view

        if let button = statusItem.button {
            button.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                view.topAnchor.constraint(equalTo: button.topAnchor),
                view.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
            button.action = #selector(togglePopover)
            button.target = self
            button.sendAction(on: [.leftMouseUp])
        }
    }

    // MARK: - Popover

    func setupPopover() {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 260, height: 320)
        popover.behavior = isPinned ? .applicationDefined : .transient
        popover.animates = true
        popover.delegate = self

        let popoverView = makePopoverView(onHoverSection: { [weak self] section in
            self?.handleSectionHover(section)
        })

        let hosting = NSHostingController(rootView: popoverView)
        // Track SwiftUI's size so the popover grows and shrinks when a row's
        // details expand inline (and when the suggestion banner comes and goes).
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
    }

    /// The overview, wired to this delegate's live services and actions.
    private func makePopoverView(onHoverSection: ((PopoverSection?) -> Void)?) -> PopoverView {
        PopoverView(
            monitor: monitor,
            onHoverSection: onHoverSection,
            benchEngine: benchEngine,
            speedHistory: netSpeedTester.history,
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            // Support lives in Settings, and Settings means *this* window —
            // the one openSettings() builds with the live helperClient and
            // monitor. The ⌘, menu item lands here too, via
            // installSettingsMenuOverride().
            onOpenSupport: { [weak self] in
                self?.openSettings()
            },
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.setPinned(!self.isPinned)
            },
            inlineDetail: { [weak self] section in
                guard let self else { return AnyView(EmptyView()) }
                return AnyView(DetailPanelChrome(pinned: false, section: section.rawValue, onTogglePin: { [weak self] in
                    self?.pinPanel(section, topLeft: nil)
                }) {
                    self.detailContent(for: section)
                })
            }
        )
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            closeAll()
        } else {
            // Pin may have been flipped from Shortcuts since the last show.
            popover.behavior = isPinned ? .applicationDefined : .transient
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // The menu bar app runs for weeks: opening it is when a plan bought elsewhere shows up.
            Task { await ProStore.shared.refreshOnReturn() }
        }
    }

    // MARK: - Detail Panel (separate window)

    func setupDetailPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 230, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true

        detailPanel = panel
    }

    /// True while an NSSharingServicePicker spawned from a panel is in flight.
    private var shareHoldActive = false

    func handleSectionHover(_ section: PopoverSection?) {
        // Inline mode shows details inside the popover instead.
        if DetailPanelStyle.current == .inline {
            if detailPanel?.isVisible == true { hideDetailPanel() }
            return
        }
        // Cancel any pending dismiss
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        if shareHoldActive && section == nil { return }   // picker open: ignore hover-out

        if let section = section {
            // Already pinned in its own window — don't stack a hover copy beside it.
            if pinnedPanels[section] != nil {
                hideDetailPanel()
                return
            }
            currentSection = section
            showDetailPanel(for: section)
        } else {
            // Delay dismiss to allow moving mouse to the detail panel
            let work = DispatchWorkItem { [weak self] in
                guard self?.shareHoldActive != true else { return }
                self?.hideDetailPanel()
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    private func showDetailPanel(for section: PopoverSection) {
        guard let panel = detailPanel,
              let popoverWindow = popover.contentViewController?.view.window else {
            return
        }

        let cornerRadius: CGFloat = 20
        let wrappedView = makeWrappedView(for: section)

        // Reuse existing hosting view to prevent memory growth
        if let existing = detailHostingView {
            existing.rootView = wrappedView
        } else {
            let hostingView = NSHostingView(rootView: wrappedView)
            hostingView.frame = NSRect(x: 0, y: 0, width: 230, height: 400)
            detailHostingView = hostingView
            panel.contentView = hostingView
        }

        guard let hostingView = detailHostingView else { return }

        // Ensure no opaque background leaks through rounded corners
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = .clear
        hostingView.layer?.cornerRadius = cornerRadius
        hostingView.layer?.masksToBounds = true
        if #available(macOS 13.0, *) {
            hostingView.layer?.cornerCurve = .continuous
        }

        // Position snug to the left of the popover (1px gap)
        let popoverFrame = popoverWindow.frame

        // Size to fit content exactly. Width is pinned to the content width (260) so a
        // scroll bar can never widen the panel or shift the content; height comes from
        // the fitting size, which the ScrollIfNeeded modifier caps at the screen height.
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let panelWidth: CGFloat = 260
        let panelHeight = min(fittingSize.height, panelMaxHeight)
        let panelX = popoverFrame.minX - panelWidth - 1
        let panelY = popoverFrame.maxY - panelHeight

        panel.setFrame(NSRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight),
                       display: true)

        panel.orderFront(nil)
    }

    /// Freeze the panel while the pointer is over the process list (so rows don't
    /// reshuffle and the kill-confirm survives); clear any armed kill when leaving.
    func setProcessHover(_ hovering: Bool) {
        processListFrozen = hovering
        if !hovering { monitor.pendingKillPID = nil }
    }

    func hideDetailPanel() {
        detailPanel?.orderOut(nil)
        currentSection = nil
        monitor.pendingKillPID = nil
        // Collapse the Traceroute/MTR disclosure on dismiss (the session keeps running
        // underneath and its values are restored when the user re-expands it).
        UserDefaults.standard.set(false, forKey: "traceExpanded")
    }

    @ViewBuilder
    private func detailContent(for section: PopoverSection) -> some View {
        switch section {
        case .cpu:
            CPUDetailPanel(
                stats: monitor.snapshot.cpu,
                history: monitor.cpuHistory.values,
                topProcesses: monitor.snapshot.topProcessesByCPU,
                onKill: { pid, force in await self.monitor.killProcess(pid: pid, force: force) },
                onProcessHover: { [weak self] hovering in self?.setProcessHover(hovering) },
                armedPID: Binding(get: { self.monitor.pendingKillPID },
                                  set: { self.monitor.pendingKillPID = $0 })
            )
        case .memory:
            MemoryDetailPanel(
                stats: monitor.snapshot.memory,
                history: monitor.memoryHistory.values,
                topProcesses: monitor.snapshot.topProcessesByMemory,
                onKill: { pid, force in await self.monitor.killProcess(pid: pid, force: force) },
                onProcessHover: { [weak self] hovering in self?.setProcessHover(hovering) },
                armedPID: Binding(get: { self.monitor.pendingKillPID },
                                  set: { self.monitor.pendingKillPID = $0 })
            )
        case .disk:
            #if APPSTORE
            DiskDetailPanel(
                stats: monitor.snapshot.disk,
                readHistory: monitor.diskReadHistory.values,
                writeHistory: monitor.diskWriteHistory.values,
                hasIOData: monitor.helperClient.isConnected,
                speedTester: diskSpeedTester
            )
            #else
            DiskDetailPanel(
                stats: monitor.snapshot.disk,
                readHistory: monitor.diskReadHistory.values,
                writeHistory: monitor.diskWriteHistory.values,
                speedTester: diskSpeedTester
            )
            #endif
        case .network:
            NetworkDetailPanel(
                stats: monitor.snapshot.network,
                downloadHistory: monitor.netDownHistory.values,
                uploadHistory: monitor.netUpHistory.values,
                speedTester: netSpeedTester,
                traceStart: { host in await self.traceStart(host) },
                traceStop: { await self.traceStop() },
                tracePoll: { await self.tracePoll() },
                onOpenTracerouteWindow: { [weak self] in self?.openTracerouteWindow() },
                lineTestModel: lineTestModel,
                onOpenLineTestWindow: { [weak self] in self?.openLineTestWindow() }
            )
        case .gpu:
            GPUDetailPanel(
                stats: monitor.snapshot.gpu,
                history: monitor.gpuHistory.values
            )
        case .bench:
            BenchDetailPanel(engine: benchEngine)
        case .thermal:
            ThermalDetailPanel(
                thermalLevel: monitor.snapshot.system.thermalLevel,
                fanStats: monitor.snapshot.fans
            )
        case .battery:
            BatteryDetailPanel(
                stats: monitor.snapshot.battery
            )
        case .awake:
            KeepAwakeDetailPanel(keepAwake: KeepAwake.shared,
                                 extrasAvailable: keepAwakeExtrasAvailable(monitor),
                                 helperNeedsUpdate: keepAwakeHelperNeedsUpdate(monitor))
        }
    }

    func closeAll() {
        popover.performClose(nil)
        hideDetailPanel()
    }

    // MARK: - Settings

    /// Points the app menu's ⌘, "Settings…" item at `openSettings()`.
    ///
    /// Left alone, that item opens the SwiftUI `Settings` scene, which is a
    /// second window built without the live helperClient and monitor — so the
    /// helper row reads "Not connected" forever and Recommendations "Reset"
    /// does nothing. Every other route to Settings goes through
    /// `openSettings()`; this makes ⌘, agree with them.
    ///
    /// Retargeting (rather than adding a `Window` scene, or dropping the
    /// `Settings` scene and hand-building the menu item) is deliberate: Blip is
    /// LSUIElement, where a `Window` scene materialises at launch and never
    /// leaves the window list — the 1.7.1/1.8.0 phantom window. The `Settings`
    /// scene is on-demand and safe to keep; we just never open it.
    func installSettingsMenuOverride(attemptsLeft: Int = 10) {
        if retargetSettingsMenuItem() {
            observeAppMenuRebuilds()
            return
        }
        // The main menu is built by SwiftUI and isn't guaranteed to exist yet at
        // applicationDidFinishLaunching. Retry on the next few runloop turns.
        guard attemptsLeft > 0 else { return }
        DispatchQueue.main.async { [weak self] in
            self?.installSettingsMenuOverride(attemptsLeft: attemptsLeft - 1)
        }
    }

    /// SwiftUI owns the app menu and rebuilds it (the delegate is its own
    /// AppKitMainMenuItem, so we can't take it). Re-apply the retarget whenever
    /// the menu's items change, so a rebuild can't quietly restore the scene.
    private func observeAppMenuRebuilds() {
        guard let appMenu = NSApp.mainMenu?.item(at: 0)?.submenu, appMenuObserver == nil else { return }
        appMenuObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didChangeItemNotification, object: appMenu, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                _ = AppDelegate.shared?.retargetSettingsMenuItem()
            }
        }
    }

    /// Returns true once the app menu's Settings item points at `openSettings()`.
    func retargetSettingsMenuItem() -> Bool {
        guard let appMenu = NSApp.mainMenu?.item(at: 0)?.submenu else { return false }
        var found = false
        for item in appMenu.items where isSettingsMenuItem(item) {
            found = true
            // Skip if already ours — setting target/action posts
            // didChangeItemNotification, and this runs from that notification.
            guard item.target !== self || item.action != #selector(openSettingsFromMenu(_:)) else { continue }
            item.target = self
            item.action = #selector(openSettingsFromMenu(_:))
        }
        return found
    }

    private func isSettingsMenuItem(_ item: NSMenuItem) -> Bool {
        // SwiftUI doesn't build the item with AppKit's showSettingsWindow: — it
        // uses a private target and a generic `menuAction:` selector, so a
        // selector match finds nothing. Match how the user actually reaches it:
        // the only ⌘, item in the app menu. The selector check stays for
        // AppKit-built items, in case a future SDK goes back to them.
        if let action = item.action,
           ["showSettingsWindow:", "showPreferencesWindow:"].contains(NSStringFromSelector(action)) {
            return true
        }
        return item.keyEquivalent == "," && item.keyEquivalentModifierMask == [.command]
    }

    @objc private func openSettingsFromMenu(_ sender: Any?) {
        openSettings()
    }

    private var proSheetObserver: NSObjectProtocol?

    func openSettings() {
        closeAll()

        // Reuse the cached window even when it's closed. `isReleasedWhenClosed`
        // is false, so a closed Settings window is still a live NSWindow — the
        // old `isVisible` check fell through and built a brand-new one on every
        // reopen, which briefly put two "Blip Settings" windows in the window
        // list and threw away the window's state each time.
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            showDockIconForWindows()
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(helperClient: monitor.helperClient, monitor: monitor)
        let hostingController = NSHostingController(rootView: settingsView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = String(localized: "Blip Settings", comment: "Title of the settings window")
        window.identifier = NSUserInterfaceItemIdentifier("blip-settings")
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.center()
        window.setFrameAutosaveName("BlipSettings")
        window.isReleasedWhenClosed = false
        window.delegate = self
        settingsWindow = window

        window.makeKeyAndOrderFront(nil)
        showDockIconForWindows()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Traceroute Window

    func openTracerouteWindow() {
        // Traceroute is Blip Pro: a locked request opens the Pro tab instead.
        guard ProCache.allows(.traceroute) else {
            NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
            return
        }
        closeAll()
        // Same reuse rule as the settings window: a closed window is still a
        // live NSWindow, so reuse it instead of building a replacement.
        if let existing = tracerouteWindow {
            existing.makeKeyAndOrderFront(nil)
            showDockIconForWindows()
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = TracerouteWindowView(
            start: { host in await self.traceStart(host) },
            stop: { await self.traceStop() },
            poll: { await self.tracePoll() }
        )
        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = String(localized: "Traceroute Map", comment: "Title of the traceroute map window")
        window.identifier = NSUserInterfaceItemIdentifier("blip-traceroute")
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 560, height: 620))
        window.center()
        window.setFrameAutosaveName("BlipTraceroute")
        window.isReleasedWhenClosed = false
        window.delegate = self
        tracerouteWindow = window

        window.makeKeyAndOrderFront(nil)
        showDockIconForWindows()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Cable Speed Test Window

    func openLineTestWindow() {
        // The Cable Speed Test is Blip Pro: a locked request opens the Pro tab instead.
        guard ProCache.allows(.cableSpeedTest) else {
            NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
            return
        }
        closeAll()
        if let existing = lineTestWindow {
            existing.makeKeyAndOrderFront(nil)
            showDockIconForWindows()
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hostingController = NSHostingController(rootView: LineTestWindowView(model: lineTestModel))
        let window = NSWindow(contentViewController: hostingController)
        window.title = String(localized: "Cable Speed Test", comment: "Title of the local (iperf3) cable speed test window")
        window.identifier = NSUserInterfaceItemIdentifier("blip-linetest")
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 560, height: 680))
        window.center()
        window.setFrameAutosaveName("BlipLineTest")
        window.isReleasedWhenClosed = false
        window.delegate = self
        lineTestWindow = window

        window.makeKeyAndOrderFront(nil)
        showDockIconForWindows()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Dock icon (only while a real window is open)

    /// Shows the app in the Dock when any Blip window is visible — the menu-bar
    /// popover/panels don't count, matching the "windows show a Dock icon" behavior.
    private func showDockIconForWindows() {
        NSApp.setActivationPolicy(.regular)
    }

    private func updateActivationPolicyForOpenWindows() {
        let anyVisible = [settingsWindow, tracerouteWindow, lineTestWindow, migrationWindow].contains { $0?.isVisible == true }
        NSApp.setActivationPolicy(anyVisible ? .regular : .accessory)
    }

    func windowWillClose(_ notification: Notification) {
        // After this window closes, drop the Dock icon if no Blip windows remain.
        DispatchQueue.main.async { [weak self] in
            self?.updateActivationPolicyForOpenWindows()
        }
    }

    // MARK: - Pinning

    /// Pinned: the popover ignores outside clicks, can be dragged off into its
    /// own floating window, and reopens at launch. Clicking the menu bar item
    /// still hides it.
    private var isPinned: Bool { UserDefaults.standard.bool(forKey: "popoverPinned") }

    func setPinned(_ pinned: Bool) {
        UserDefaults.standard.set(pinned, forKey: "popoverPinned")
        popover.behavior = pinned ? .applicationDefined : .transient
        if !pinned, popover.isDetached { closeAll() }
    }

    func restorePinnedPopover() {
        guard isPinned else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.popover.isShown, let button = self.statusItem.button else { return }
            self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverWillShow(_ notification: Notification) {
        unifyPopoverMaterial()
    }

    func popoverDidShow(_ notification: Notification) {
        unifyPopoverMaterial()
    }

    func popoverShouldDetach(_ popover: NSPopover) -> Bool {
        isPinned
    }

    func popoverDidDetach(_ popover: NSPopover) {
        // A pinned window stays above other apps' windows, like the popover did.
        popover.contentViewController?.view.window?.level = .floating
        unifyPopoverMaterial()
    }

    /// One material for the whole popover. NSPopover's frame already paints `.popover`
    /// across the frame and the arrow, but that view follows the window's key state, and a
    /// transient popover off an LSUIElement status item is rarely key, so it rendered the
    /// dimmed, inactive variant. The content used to stack its own always-active material on
    /// top to compensate, which made the content darker than the arrow and the frame's inset
    /// (a lighter band across the top). Now the content paints nothing and the frame's own
    /// layer is held active, so arrow, inset and content share one surface that matches the
    /// detail panels (which use the same material, also held active). On macOS 26+ the same
    /// material is placed inside the frame's Liquid Glass, see below. `-BlipDumpPopoverFrame` (DEBUG) writes
    /// the frame's view tree to /tmp/blip-popover-frame.txt for the next time Apple moves it.
    private func unifyPopoverMaterial() {
        guard let window = popover?.contentViewController?.view.window,
              let frameView = window.contentView?.superview ?? window.contentView else { return }
        for effect in Self.visualEffectViews(in: frameView) {
            effect.material = .popover
            effect.state = .active
        }
        // macOS 26+: the frame hosts a Liquid Glass view above that material, and the glass is
        // what renders — paler and far more see-through than the `.popover` material the detail
        // panels use. Hiding it leaves no background (field-tested), and tinting it only shifts
        // the glass's colour, never its brightness (field-tested too). So the panels' own
        // material goes INSIDE the glass as its content: the glass clips its content to its own
        // outline, caret included, and the material over glass is exactly what the content area
        // used to draw. Found by type, so older systems are untouched.
        if #available(macOS 26, *) {
            for glass in Self.glassEffectViews(in: frameView) where !(glass.contentView is PopoverGlassFill) {
                let fill = PopoverGlassFill(frame: glass.bounds)
                fill.autoresizingMask = [.width, .height]
                fill.material = .popover
                fill.blendingMode = .behindWindow
                fill.state = .active
                glass.contentView = fill
            }
        }
        #if DEBUG
        if Foundation.ProcessInfo.processInfo.arguments.contains("-BlipDumpPopoverFrame") {
            var out = ""
            func chain(_ t: AnyClass) -> String { var c: AnyClass? = t; var n: [String] = []; while let k = c { n.append(NSStringFromClass(k)); c = class_getSuperclass(k) }; return n.prefix(4).joined(separator: " < ") }
            func dump(_ v: NSView, _ depth: Int) {
                var extra = ""
                if let e = v as? NSVisualEffectView { extra += " material=\(e.material.rawValue) state=\(e.state.rawValue) mask=\(e.maskImage.map { "\($0.size)" } ?? "nil")" }
                if let l = v.layer { extra += " layerMask=\(l.mask.map { NSStringFromClass(type(of: $0)) } ?? "nil") radius=\(l.cornerRadius)" }
                if #available(macOS 26, *), let g = v as? NSGlassEffectView { extra += " GLASS radius=\(g.cornerRadius) tint=\(String(describing: g.tintColor)) content=\(g.contentView.map { NSStringFromClass(type(of: $0)) } ?? "nil")" }
                out += String(repeating: "  ", count: depth) + chain(type(of: v)) + " \(v.frame)" + extra + (v.isHidden ? " HIDDEN" : "") + "\n"
                v.subviews.forEach { dump($0, depth + 1) }
            }
            var root: NSView = frameView
            while let s = root.superview { root = s }
            out += "POPOVER WINDOW \(NSStringFromClass(type(of: window))) appearance=\(window.effectiveAppearance.name.rawValue)\n"
            dump(root, 0)
            try? out.write(toFile: "/tmp/blip-popover-frame.txt", atomically: true, encoding: .utf8)
        }
        #endif
    }

    /// The `.popover` material placed inside the popover's glass (macOS 26+); its own type so a
    /// re-show can tell it from anything AppKit might put there.
    private final class PopoverGlassFill: NSVisualEffectView {}

    @available(macOS 26, *)
    private static func glassEffectViews(in view: NSView) -> [NSGlassEffectView] {
        var found: [NSGlassEffectView] = []
        if let glass = view as? NSGlassEffectView { found.append(glass) }
        for sub in view.subviews { found += glassEffectViews(in: sub) }
        return found
    }

    private static func visualEffectViews(in view: NSView) -> [NSVisualEffectView] {
        var found: [NSVisualEffectView] = []
        if let effect = view as? NSVisualEffectView { found.append(effect) }
        for sub in view.subviews { found += visualEffectViews(in: sub) }
        return found
    }

    func popoverDidClose(_ notification: Notification) {
        hideDetailPanel()
    }

    // MARK: - Keep Awake

    func setupKeepAwake() {
        let keepAwake = KeepAwake.shared
        #if APPSTORE
        keepAwake.extrasBackend = HelperKeepAwakeExtras(client: monitor.helperClient)
        #else
        // A reboot can leave lid-closed sleep off from a past session.
        LocalKeepAwakeExtras.host.recoverAfterUncleanExit()
        #endif
        monitor.$snapshot
            .receive(on: RunLoop.main)
            .sink { snapshot in
                let battery = snapshot.battery
                keepAwake.updateBattery(isPresent: battery.isPresent,
                                        onBattery: battery.powerSource == "Battery" && !battery.isCharging,
                                        level: battery.level)
            }
            .store(in: &cancellables)
    }

    // MARK: - Live Refresh

    func setupLiveRefresh() {
        monitor.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, !self.processListFrozen else { return }
                self.refreshPinnedPanels()
                guard let section = self.currentSection,
                      let panel = self.detailPanel, panel.isVisible else { return }
                self.refreshDetailContent(for: section)
            }
            .store(in: &cancellables)
    }

    private func refreshDetailContent(for section: PopoverSection) {
        guard detailPanel != nil else { return }
        if let existing = detailHostingView {
            existing.rootView = makeWrappedView(for: section)
        }
    }

    /// The most a detail panel may grow — capped to the visible height of the screen
    /// it appears on (minus a margin) so it always fits regardless of display size /
    /// scaling. Content taller than this scrolls.
    private var panelMaxHeight: CGFloat {
        let screen = popover.contentViewController?.view.window?.screen
            ?? detailPanel?.screen ?? NSScreen.main
        let h = screen?.visibleFrame.height ?? 800
        return max(220, h - 24)
    }

    /// Builds the styled, scroll-when-needed, hover-tracking wrapper around a panel.
    private func makeWrappedView(for section: PopoverSection, pinned: Bool = false) -> AnyView {
        let cornerRadius: CGFloat = 20
        return AnyView(
            DetailPanelChrome(pinned: pinned, section: section.rawValue, onTogglePin: { [weak self] in
                self?.togglePanelPin(section)
            }) {
                detailContent(for: section)
            }
                .frame(width: 260)
                .modifier(ScrollIfNeeded(maxHeight: panelMaxHeight))
                .frame(width: 260)
                .background(
                    VisualEffectView(material: .popover, blendingMode: .behindWindow, cornerRadius: cornerRadius)
                )
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .onHover { [weak self] hovering in
                    // Pinned windows stay put; only the hover panel dismisses.
                    guard !pinned else { return }
                    if hovering {
                        self?.dismissWorkItem?.cancel()
                        self?.dismissWorkItem = nil
                    } else {
                        self?.handleSectionHover(nil)
                    }
                }
        )
    }

    // MARK: - Pinned detail panels

    private static let pinnedPanelsKey = "pinnedDetailPanels"

    func togglePanelPin(_ section: PopoverSection) {
        if pinnedPanels[section] != nil {
            unpinPanel(section)
        } else {
            pinPanel(section, topLeft: nil)
        }
    }

    /// Tears a section's panel off into a floating window that live-refreshes,
    /// can be dragged anywhere, and survives the popover closing and relaunch.
    func pinPanel(_ section: PopoverSection, topLeft: NSPoint?) {
        guard pinnedPanels[section] == nil else { return }

        // Appear exactly where the hover panel was, else beside the popover,
        // else near the top-right of the screen.
        let origin: NSPoint
        if let topLeft {
            origin = topLeft
        } else if let hover = detailPanel, hover.isVisible, currentSection == section {
            origin = NSPoint(x: hover.frame.minX, y: hover.frame.maxY)
        } else if let popoverFrame = popover.contentViewController?.view.window?.frame, popover.isShown {
            origin = NSPoint(x: popoverFrame.minX - 261, y: popoverFrame.maxY)
        } else {
            let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            origin = NSPoint(x: visible.maxX - 540, y: visible.maxY - 8)
        }

        let host = NSHostingView(rootView: makeWrappedView(for: section, pinned: true))
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        host.layer?.cornerRadius = 20
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = host

        let height = min(host.fittingSize.height, panelMaxHeight)
        panel.setFrame(NSRect(x: origin.x, y: origin.y - height, width: 260, height: height), display: true)
        panel.orderFrontRegardless()

        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.savePinnedPanels() }
        }
        pinnedPanels[section] = PinnedPanel(panel: panel, host: host, moveObserver: observer)
        if currentSection == section { hideDetailPanel() }
        savePinnedPanels()
    }

    private func unpinPanel(_ section: PopoverSection) {
        guard let pinned = pinnedPanels.removeValue(forKey: section) else { return }
        NotificationCenter.default.removeObserver(pinned.moveObserver)
        pinned.panel.orderOut(nil)
        savePinnedPanels()
    }

    /// Re-renders pinned panels with fresh data, keeping each window's top
    /// edge where the user left it as its content grows or shrinks.
    private func refreshPinnedPanels() {
        for (section, pinned) in pinnedPanels {
            pinned.host.rootView = makeWrappedView(for: section, pinned: true)
            pinned.host.layoutSubtreeIfNeeded()
            let height = min(pinned.host.fittingSize.height, panelMaxHeight)
            let frame = pinned.panel.frame
            if abs(frame.height - height) > 0.5 {
                pinned.panel.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height),
                                      display: true)
            }
        }
    }

    private func savePinnedPanels() {
        let saved = pinnedPanels.reduce(into: [String: String]()) { dict, entry in
            let frame = entry.value.panel.frame
            dict[entry.key.rawValue] = "\(Int(frame.minX)),\(Int(frame.maxY))"
        }
        UserDefaults.standard.set(saved, forKey: Self.pinnedPanelsKey)
    }

    func restorePinnedPanels() {
        guard let saved = UserDefaults.standard.dictionary(forKey: Self.pinnedPanelsKey) as? [String: String] else { return }
        for (raw, position) in saved.sorted(by: { $0.key < $1.key }) {
            guard let section = PopoverSection(rawValue: raw) else { continue }
            let parts = position.split(separator: ",").compactMap { Double($0) }
            var topLeft: NSPoint?
            if parts.count == 2 {
                let point = NSPoint(x: parts[0], y: parts[1])
                // Skip positions on a display that's no longer attached.
                if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(NSPoint(x: point.x + 20, y: point.y - 20)) }) {
                    topLeft = point
                }
            }
            pinPanel(section, topLeft: topLeft)
        }
    }

    // MARK: - Event Monitor

    func setupEventMonitor() {
        eventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            // A share picker (or the compose window it spawns) is mid-flight: the click
            // that picks a service must not tear the popover + panel down around it.
            guard self?.shareHoldActive != true, self?.isPinned != true else { return }
            self?.closeAll()
        }

        // Observer closures are @Sendable; they run on .main, so assumeIsolated is the
        // honest bridge back to this main-actor object (store target builds Swift-6-strict).
        NotificationCenter.default.addObserver(forName: .blipShareHoldBegan, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shareHoldActive = true
                self.dismissWorkItem?.cancel()
                self.dismissWorkItem = nil
                // The transient popover would ALSO auto-close on the picker click (AppKit-
                // level, below our monitor) — suspend that while the share is in flight.
                self.popover.behavior = .applicationDefined
            }
        }
        NotificationCenter.default.addObserver(forName: .blipShareHoldEnded, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shareHoldActive = false
                self.popover.behavior = self.isPinned ? .applicationDefined : .transient
            }
        }
    }
}

// MARK: - Scroll-if-needed

/// Shows content at its natural height up to `maxHeight`, and scrolls it past that.
///
/// The content always sits in the same ScrollView. Swapping one in only once the content
/// grew too tall gave the content a new identity, which threw away its `@State`: on a
/// small screen, opening Speed Test or Traceroute closed itself again.
struct ScrollIfNeeded: ViewModifier {
    let maxHeight: CGFloat

    func body(content: Content) -> some View {
        CappedHeight(maxHeight: maxHeight) {
            ScrollView(.vertical) { content }
                .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Its one child's ideal height, capped. A ScrollView's ideal height is its content's.
private struct CappedHeight: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - Visual Effect View

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        if cornerRadius > 0 {
            view.maskImage = Self.roundedMask(cornerRadius: cornerRadius)
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        if cornerRadius > 0 {
            nsView.maskImage = Self.roundedMask(cornerRadius: cornerRadius)
        } else {
            nsView.maskImage = nil
        }
    }

    private static func roundedMask(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }
}
