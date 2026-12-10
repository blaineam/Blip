import XCTest
import SwiftUI
import AppKit
@testable import Blip

// QA screenshots of the Cable Speed Test views, written as PNGs when LT_SHOTS_DIR is set
// (xcodebuild: TEST_RUNNER_LT_SHOTS_DIR=/dir). Without it the tests only assert the PNGs encode.
// Rendered off-screen in the silent QA guest; never on the owner's Mac.

@MainActor
final class LineQualityShotTests: XCTestCase {
    private var dir: URL? {
        ProcessInfo.processInfo.environment["LT_SHOTS_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func png<V: View>(_ view: V, width: CGFloat, name: String, dark: Bool, locale: String) throws {
        let themed = view
            .environment(\.locale, Locale(identifier: locale))
            .environment(\.colorScheme, dark ? .dark : .light)
            .background(dark ? Color(white: 0.11) : Color(white: 0.97))
        let r = ViewHost.render(themed, width: width, height: 900, prefs: ["netLineTestExpanded": true])
        defer { r.close() }
        let h = max(r.fitting.height, 100)
        r.host.frame = CGRect(x: 0, y: 0, width: width, height: h)
        r.window.setContentSize(CGSize(width: width, height: h))
        r.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        r.host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(r.host.bitmapImageRepForCachingDisplay(in: r.host.bounds))
        r.host.cacheDisplay(in: r.host.bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(data.count, 1000)
        if let dir {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent("\(name)-\(locale)-\(dark ? "dark" : "light").png"))
        }
    }

    private func finished(link: Int = 10_000, up: Double = 2_300) -> LineQualityModel {
        let d = UserDefaults(suiteName: "linetest.shots.\(UUID().uuidString)")!
        d.set("10.0.0.10", forKey: "lineTest.host"); d.set(["nas.local", "192.168.1.5"], forKey: "lineTest.recent")
        d.set("Office run", forKey: "lineTest.label")
        let model = LineQualityModel(defaults: d)
        let ramp = (0..<30).map { 9_200 + Double($0 % 5) * 40 }
        model.update(LineProgress(phase: .download, fraction: 0.4, liveMbps: 9_300))
        model.finish(LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en7", medium: .ethernet, speedMbps: link, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 100), sent: 100),
            download: LineTCPResult(mbps: 9_410, bytes: 32_000_000_000, streams: 4, retransmits: 0, intervals: ramp, serverCPUPercent: 40, clientCPUCores: 1),
            upload: LineTCPResult(mbps: up, bytes: 8_000_000_000, streams: 4, retransmits: nil, intervals: Array(repeating: up, count: 30), serverCPUPercent: 99, clientCPUCores: 1),
            udpDownload: nil, udpUpload: nil, notes: []))
        return model
    }

    func testShots() throws {
        for locale in ["en", "de", "ja", "zh-Hans"] {
            for dark in [false, true] {
                let idle = LineQualityModel(defaults: UserDefaults(suiteName: "linetest.shots.\(UUID().uuidString)")!)
                idle.host = "10.0.0.10"
                try png(LineTestSection(model: idle, onOpenWindow: {}).padding(12), width: 300, name: "mac-section-idle", dark: dark, locale: locale)
                try png(LineTestSection(model: finished(), onOpenWindow: {}).padding(12), width: 300, name: "mac-section-result", dark: dark, locale: locale)
                try png(LineTestWindowView(model: finished()), width: 640, name: "mac-window-result", dark: dark, locale: locale)
                try png(LineTestWindowView(model: idle), width: 640, name: "mac-window-idle", dark: dark, locale: locale)
                let m = finished().measurements!
                try png(LineShareCardView(card: LineShareCard(measurements: m, verdict: LineQualityVerdict.evaluate(m), label: "Office run")), width: 720, name: "mac-sharecard", dark: dark, locale: locale)
            }
        }
    }

    /// Live run through the real model against an iperf3 server (LT_LIVE_SERVER, e.g. via
    /// TEST_RUNNER_LT_LIVE_SERVER=10.0.0.10:5201). Skipped when unset. Captures the running and
    /// result views and prints the verdict so a QA pass can read it from the log.
    func testLiveRun() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["LT_LIVE_SERVER"], !server.isEmpty else { throw XCTSkip("LT_LIVE_SERVER not set") }
        let model = LineQualityModel(defaults: UserDefaults(suiteName: "linetest.live.\(UUID().uuidString)")!)
        model.host = server
        model.targetRaw = env["LT_LIVE_TARGET"] ?? "10G"
        model.minutes = 0
        model.start()
        var shotRunning = false
        let deadline = Date().addingTimeInterval(240)
        while (model.running || model.verdict == nil && model.errorText == nil) && Date() < deadline {
            try await Task.sleep(nanoseconds: 300_000_000)
            if !shotRunning, model.running, model.downCurve.count >= 5, model.progress?.phase == .download {
                try png(LineTestWindowView(model: model), width: 640, name: "live-window-running", dark: false, locale: "en")
                try png(LineTestSection(model: model, onOpenWindow: {}).padding(12), width: 300, name: "live-section-running", dark: false, locale: "en")
                shotRunning = true
            }
        }
        XCTAssertNil(model.errorText, "live run failed: \(model.errorText ?? "")")
        let v = try XCTUnwrap(model.verdict, "no verdict")
        let m = try XCTUnwrap(model.measurements)
        print("LIVE-VERDICT overall=\(v.overall) title=\(v.title) down=\(m.download?.mbps ?? -1) up=\(m.upload?.mbps ?? -1) link=\(m.link?.speedMbps ?? -1)")
        for f in v.findings { print("LIVE-FINDING [\(f.severity)] \(f.code): \(f.message)") }
        XCTAssertTrue(shotRunning, "never saw the running state")
        try png(LineTestWindowView(model: model), width: 640, name: "live-window-result", dark: false, locale: "en")
        try png(LineTestSection(model: model, onOpenWindow: {}).padding(12), width: 300, name: "live-section-result", dark: false, locale: "en")
        try png(LineShareCardView(card: LineShareCard(measurements: m, verdict: v, label: "Live run")), width: 720, name: "live-sharecard", dark: false, locale: "en")
    }

    /// A clean 10G line (every check green, 9.4 Gbit/s each way) must read Qualified, never Marginal,
    /// in the UI the person sees.
    func testCleanTenGigReadsQualified() throws {
        let d = UserDefaults(suiteName: "linetest.qualified.\(UUID().uuidString)")!
        d.set("10.0.0.10", forKey: "lineTest.host")
        let m = LineQualityModel(defaults: d)
        let steady = Array(repeating: 9_400.0, count: 30)
        let udp = LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: 1_000_000, lost: 0, jitterMs: 0.02, outOfOrder: 0, receiveBufferBytes: 8 << 20)
        let meas = LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en7", medium: .ethernet, speedMbps: 10_000, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.3, count: 100), sent: 100),
            download: LineTCPResult(mbps: 9_400, bytes: 35_000_000_000, streams: 4, retransmits: 0, intervals: steady, serverCPUPercent: 40, clientCPUCores: 1),
            upload: LineTCPResult(mbps: 9_350, bytes: 35_000_000_000, streams: 4, retransmits: 0, intervals: steady, serverCPUPercent: 40, clientCPUCores: 1),
            udpDownload: udp, udpUpload: udp, notes: [])
        m.finish(meas)
        let v = try XCTUnwrap(m.verdict)
        XCTAssertEqual(v.overall, .pass)
        // The headline is localized: run with -testLanguage de and it reads in German.
        XCTAssertEqual(v.title, String(localized: "Qualified for \("10G")"))
        XCTAssertFalse(v.findings.contains { $0.severity != .pass && $0.category != .info }, "\(v.findings)")
        try png(LineTestWindowView(model: m), width: 640, name: "mac-window-qualified", dark: false, locale: "en")
    }
}
