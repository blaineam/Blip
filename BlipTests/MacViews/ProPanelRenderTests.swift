import XCTest
import SwiftUI
@testable import Blip

/// The detail panels and Settings as a Blip Pro owner sees them: traceroute, the cable test,
/// drive health and scheduled disk tests, and every settings tab.
@MainActor
final class ProPanelRenderTests: XCTestCase {
    private var pro: ProState!
    private var prefs: DefaultsSnapshot!

    override func setUp() async throws {
        pro = ProState()
        prefs = DefaultsSnapshot()
        pro.set(.store)
        AX.enable()
    }
    override func tearDown() async throws {
        pro.restore()
        prefs.restore()
        AX.enable(false)
    }

    // MARK: Traceroute

    @MainActor private final class TraceRecorder {
        var started: [String] = []
        var stops = 0
        var running = false
        var hops: [HelperTraceHop] = []
    }

    private func networkPanel(_ trace: TraceRecorder, model: LineQualityModel? = nil) -> NetworkDetailPanel {
        NetworkDetailPanel(stats: Fixtures.snapshot().network, downloadHistory: [1, 2, 3], uploadHistory: [3, 2, 1],
                           speedTester: SpeedTester(),
                           traceStart: { host in trace.started.append(host); trace.running = true },
                           traceStop: { trace.stops += 1; trace.running = false },
                           tracePoll: { (trace.hops, trace.running) },
                           onOpenTracerouteWindow: {}, lineTestModel: model, onOpenLineTestWindow: {})
    }

    func testTracerouteStartsAgainstTheConfiguredTargetAndStops() async {
        let trace = TraceRecorder()
        let r = await ViewHost.live(networkPanel(trace), prefs: ["traceExpanded": true, "tracerouteTarget": " 192.0.2.9 "])
        defer { r.close() }
        AX.press("detail.network.trace.start", in: r.host)
        await waitUntil("the start handler") { trace.started == ["192.0.2.9"] }
        await waitUntil("the Stop button") { AX.identifiers(r.host).contains("detail.network.trace.stop") }
        AX.press("detail.network.trace.stop", in: r.host)
        await waitUntil("the stop handler") { trace.stops == 1 }
    }

    func testARunningTracerouteIsRestoredWithItsHopTable() async {
        let trace = TraceRecorder()
        trace.running = true
        trace.hops = [
            HelperTraceHop(hop: 1, host: "192.0.2.1", sent: 5, recv: 5, lossPct: 0, lastMs: 1.2, avgMs: 1.3, bestMs: 1, worstMs: 2),
            HelperTraceHop(hop: 2, host: "*", sent: 5, recv: 0, lossPct: 100, lastMs: nil, avgMs: nil, bestMs: nil, worstMs: nil),
            HelperTraceHop(hop: 3, host: "198.51.100.3", sent: 5, recv: 4, lossPct: 20, lastMs: 120, avgMs: 110, bestMs: 90, worstMs: 200),
        ]
        let r = await ViewHost.live(networkPanel(trace), prefs: ["traceExpanded": true])
        defer { r.close() }
        await waitUntil("the restored session") { AX.identifiers(r.host).contains("detail.network.trace.stop") }
        let empty = await ViewHost.live(networkPanel(TraceRecorder()), prefs: ["traceExpanded": true])
        defer { empty.close() }
        XCTAssertGreaterThan(r.fitting.height, empty.fitting.height, "the hop table takes room")
        XCTAssertTrue(trace.started.isEmpty, "restoring never restarts the session")
    }

    // MARK: Cable speed test

    private func model(_ name: String, host: String = "127.0.0.1:1") -> LineQualityModel {
        let d = Fixtures.scratchDefaults("line-\(name)")
        d.set(host, forKey: "lineTest.host")
        d.set(["127.0.0.1:1"], forKey: "lineTest.recent")
        return LineQualityModel(defaults: d)
    }

    private var finished: LineMeasurements {
        LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en7", medium: .ethernet, speedMbps: 10_000, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 20), sent: 20),
            download: LineTCPResult(mbps: 9_300, bytes: 32_000_000_000, streams: 4, retransmits: 0,
                                    intervals: Array(repeating: 9_300, count: 10), serverCPUPercent: 40, clientCPUCores: 1),
            upload: LineTCPResult(mbps: 940, bytes: 3_000_000_000, streams: 4, retransmits: 2,
                                  intervals: Array(repeating: 940, count: 10), serverCPUPercent: 40, clientCPUCores: 1),
            udpDownload: nil, udpUpload: nil, notes: [])
    }

    func testCableTestShowsProgressThenStops() async {
        let m = model("running")
        m.start()
        XCTAssertTrue(m.running)
        // All on the main actor, before the run's failure can be delivered.
        m.update(LineProgress(phase: .download, fraction: 0.4, liveMbps: 9_000))
        m.update(LineProgress(phase: .upload, fraction: 0.7, liveMbps: 800))
        XCTAssertEqual(m.downCurve, [9_000])
        XCTAssertEqual(m.upCurve, [800])
        XCTAssertEqual(m.gaugeValue(for: .download), 9_000, "the finished direction shows its average")
        XCTAssertEqual(m.gaugeValue(for: .upload), 800, "the live direction shows the live figure")
        // Ordered front without yielding, for the same reason.
        let screen = ViewHost.render(LineQualityView(model: m), width: 520, height: 800)
        screen.window.orderFrontRegardless()
        let panel = ViewHost.render(LineTestSection(model: m, onOpenWindow: {}), width: 260,
                                    prefs: ["netLineTestExpanded": true])
        defer { screen.close(); panel.close() }
        let ids = AX.identifiers(screen.host)
        XCTAssertTrue(ids.isSuperset(of: ["linetest.stop", "linetest.phase"]), "\(ids)")
        AX.press("linetest.stop", in: screen.host)
        await waitUntil("the run to end") { !m.running }
    }

    func testCableTestResultAndErrorStates() async {
        let m = model("result")
        m.finish(finished)
        XCTAssertEqual(m.downCurve.count, 10)
        XCTAssertNotNil(m.verdict)
        let screen = await ViewHost.live(LineQualityView(model: m), width: 520)
        let collapsed = ViewHost.smoke(LineTestSection(model: m, onOpenWindow: {}), width: 260)
        let expanded = ViewHost.smoke(LineTestSection(model: m, onOpenWindow: {}), width: 260,
                                      prefs: ["netLineTestExpanded": true])
        XCTAssertGreaterThan(expanded.height, collapsed.height)
        defer { screen.close() }
        AX.press("linetest.change", in: screen.host)
        await waitUntil("the setup screen") { m.measurements == nil }

        m.errorText = "Couldn't reach the server."
        let failed = await ViewHost.live(LineQualityView(model: m), width: 520)
        defer { failed.close() }
        XCTAssertTrue(AX.identifiers(failed.host).contains("linetest.error"))
        ViewHost.smoke(LineTestSection(model: m, onOpenWindow: {}), width: 260, prefs: ["netLineTestExpanded": true])
        let window = ViewHost.smoke(LineTestWindowView(model: m), width: 560)
        XCTAssertGreaterThanOrEqual(window.height, 520)
    }

    func testPanelRowOpensTheFullCableTest() async {
        var opened = 0
        let m = model("open")
        let r = await ViewHost.live(LineTestSection(model: m, onOpenWindow: { opened += 1 }), width: 260,
                                    prefs: ["netLineTestExpanded": true])
        defer { r.close() }
        AX.press("detail.network.line.open", in: r.host)
        await waitUntil("the window request") { opened == 1 }
        ViewHost.smoke(networkPanel(TraceRecorder(), model: m), prefs: ["netLineTestExpanded": true])
    }

    // MARK: Disk

    func testDriveHealthAndScheduledDiskTests() async {
        var stats = Fixtures.snapshot().disk
        stats.smartStatus = "Failing"
        stats.drives = [
            Fixtures.drive(name: "Worn", percentageUsed: 90, tempC: 61, healthy: false),
            DriveHealth(name: "Enclosure", bsdName: "disk4", isInternal: false, medium: "USB", smartStatus: "Verified",
                        percentageUsed: nil, availableSpare: nil, availableSpareThreshold: nil, temperatureCelsius: nil,
                        bytesWritten: nil, bytesRead: nil, powerOnHours: nil, powerCycles: nil, unsafeShutdowns: nil,
                        mediaErrors: nil, criticalWarning: nil),
        ]
        let tester = DiskSpeedTester()
        tester.record(DiskSpeedResult(writeMBps: 3_000, readMBps: 5_000, randomReadIOPS: 900, timestamp: Date()))
        tester.record(DiskSpeedResult(writeMBps: 3_100, readMBps: 5_100, randomReadIOPS: 41_000, timestamp: Date()))
        // Already on, so opening the panel does not begin a run.
        tester.targetHealthRemaining = 10
        tester.resumeAutoRun(every: 5)
        defer { tester.autoRun = false }
        let panel = DiskDetailPanel(stats: stats, readHistory: [1, 2], writeHistory: [2, 1], speedTester: tester)
        let r = await ViewHost.live(panel, height: 1400, prefs: ["diskSpeedExpanded": true, "diskSpeedAutoRun": true])
        defer { r.close() }
        XCTAssertEqual(tester.targetHealthRemaining, 10, "the internal drive's remaining life guards the schedule")
        XCTAssertFalse(tester.autoRunAllowedNow)
        XCTAssertFalse(tester.isRunning)
        XCTAssertTrue(AX.identifiers(r.host).contains("detail.disk.speed.run"))
        let collapsed = ViewHost.smoke(panel)
        XCTAssertGreaterThan(r.fitting.height, collapsed.height)
    }

    // MARK: Keep Awake

    func testKeepAwakePanelStartsAndStops() async {
        let k = KeepAwake()
        k.defaults = Fixtures.scratchDefaults("pro-awake")
        k.assertions = MockPowerAssertions()
        let extras = MockExtras()
        k.extrasBackend = extras
        defer { k.stop() }
        let r = await ViewHost.live(KeepAwakeDetailPanel(keepAwake: k, extrasAvailable: true))
        defer { r.close() }
        AX.press("detail.awake.duration.\(KeepAwakeDuration.oneHour.rawValue)", in: r.host)
        await waitUntil("Keep Awake") { k.isActive }
        XCTAssertNotNil(k.endsAt)
        await waitUntil("the stop button") { AX.identifiers(r.host).contains("detail.awake.stop") }
        AX.press("detail.awake.stop", in: r.host)
        await waitUntil("sleep to be allowed") { !k.isActive }
        XCTAssertFalse(extras.requests.isEmpty)
    }

    // MARK: Settings

    func testEverySettingsTab() async {
        let savedExtras = KeepAwake.shared.extrasBackend
        KeepAwake.shared.extrasBackend = MockExtras()
        defer { KeepAwake.shared.extrasBackend = savedExtras; SettingsView.pendingTab = nil }
        for color in ["", "MENU_BAR", "3A86FF"] {
            for tab in 0...SettingsView.proTab {
                SettingsView.pendingTab = tab
                // The Pro tab refreshes the store, which leaves the test host the free app.
                pro.set(.store)
                let r = await ViewHost.live(SettingsView(helperClient: nil, monitor: nil), width: 520, height: 900,
                                            prefs: ["accentColorOverride": color])
                XCTAssertNil(SettingsView.pendingTab, "the requested tab is consumed")
                let ids = AX.identifiers(r.host)
                switch tab {
                case 0: XCTAssertTrue(ids.contains("settings.pingTarget"), "\(ids)")
                case 1:
                    XCTAssertTrue(ids.contains("settings.colorMode"), "\(ids)")
                    // The color well does not expose SwiftUI's identifier, so go by its words.
                    let texts = AX.texts(r.host)
                    XCTAssertEqual(texts.contains("Pick a color"), color == "3A86FF", "\(color): \(texts)")
                case 2: XCTAssertTrue(ids.contains("settings.menubar.showCPU"), "\(ids)")
                default: XCTAssertTrue(ids.contains("ProTitle"), "\(ids)")
                }
                r.close()
            }
        }
    }
}
