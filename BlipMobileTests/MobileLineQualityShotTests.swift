import XCTest
import SwiftUI
import UIKit
@testable import BlipMobile

// QA screenshots of the Cable Speed Test on iPhone and iPad sizes, written as PNGs when
// LT_SHOTS_DIR is set (xcodebuild: TEST_RUNNER_LT_SHOTS_DIR=/dir). Run in the silent QA guest only.

@MainActor
final class MobileLineQualityShotTests: XCTestCase {
    private var dir: URL? {
        ProcessInfo.processInfo.environment["LT_SHOTS_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func shoot<V: View>(_ view: V, size: CGSize, name: String, dark: Bool) throws {
        let h = Hosted(AnyView(view.preferredColorScheme(dark ? .dark : .light)), width: size.width, height: size.height)
        defer { h.close() }
        h.window.overrideUserInterfaceStyle = dark ? .dark : .light
        h.settle()
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first { h.window.windowScene = scene }
        h.window.frame = CGRect(origin: .zero, size: size)
        h.settle()
        let view = h.controller.view!
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutIfNeeded()
        var img = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
        if Self.isBlank(img) {
            img = UIGraphicsImageRenderer(bounds: view.bounds).image { ctx in view.layer.render(in: ctx.cgContext) }
        }
        let data = try XCTUnwrap(img.pngData())
        XCTAssertGreaterThan(data.count, 2000)
        if let dir {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
        }
    }

    private static func isBlank(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage, let data = cg.dataProvider?.data, let p = CFDataGetBytePtr(data) else { return true }
        let n = CFDataGetLength(data)
        var seen = Set<UInt8>()
        var i = 0
        while i < n { seen.insert(p[i]); if seen.count > 8 { return false }; i += 997 }
        return true
    }

    private func model(finished: Bool, link: Int = 10_000) -> LineQualityModel {
        let d = UserDefaults(suiteName: "linetest.shots.\(UUID().uuidString)")!
        d.set("10.0.0.10", forKey: "lineTest.host"); d.set(["nas.local", "192.168.1.5"], forKey: "lineTest.recent")
        let m = LineQualityModel(defaults: d)
        guard finished else { return m }
        let ramp = (0..<30).map { 9_200 + Double($0 % 5) * 40 }
        m.update(LineProgress(phase: .download, fraction: 0.4, liveMbps: 9_300))
        m.finish(LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en5", medium: .ethernet, speedMbps: link, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 100), sent: 100),
            download: LineTCPResult(mbps: 9_410, bytes: 32_000_000_000, streams: 4, retransmits: 0, intervals: ramp, serverCPUPercent: 40, clientCPUCores: 1),
            upload: LineTCPResult(mbps: 2_300, bytes: 8_000_000_000, streams: 4, retransmits: nil, intervals: Array(repeating: 2_300, count: 30), serverCPUPercent: 99, clientCPUCores: 1),
            udpDownload: nil, udpUpload: nil, notes: []))
        return m
    }

    func testShots() throws {
        let phone = CGSize(width: 393, height: 852), pad = CGSize(width: 820, height: 1180)
        for dark in [false, true] {
            for (label, size) in [("iphone", phone), ("ipad", pad)] {
                try shoot(NavigationStack { LineQualityScreen(model: model(finished: false)) }, size: size, name: "ios-\(label)-idle", dark: dark)
                try shoot(NavigationStack { LineQualityScreen(model: model(finished: true)) }, size: size, name: "ios-\(label)-result", dark: dark)
                try shoot(NavigationStack { LineQualityScreen(model: model(finished: true, link: 1_000)) }, size: size, name: "ios-\(label)-result-1g", dark: dark)
            }
            try shoot(SpeedScreen(tester: MobileSpeedTester(), stats: DeviceStats()), size: phone, name: "ios-speedtab", dark: dark)
        }
    }

    /// Live run through the real model against an iperf3 server (TEST_RUNNER_LT_LIVE_SERVER).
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
                try shoot(NavigationStack { LineQualityScreen(model: model) }, size: CGSize(width: 393, height: 852), name: "live-running", dark: false)
                shotRunning = true
            }
        }
        XCTAssertNil(model.errorText, "live run failed: \(model.errorText ?? "")")
        let v = try XCTUnwrap(model.verdict, "no verdict")
        let m = try XCTUnwrap(model.measurements)
        print("LIVE-VERDICT overall=\(v.overall) title=\(v.title) down=\(m.download?.mbps ?? -1) up=\(m.upload?.mbps ?? -1) link=\(m.link?.speedMbps ?? -1)")
        for f in v.findings { print("LIVE-FINDING [\(f.severity)] \(f.code): \(f.message)") }
        XCTAssertTrue(shotRunning, "never saw the running state")
        try shoot(NavigationStack { LineQualityScreen(model: model) }, size: CGSize(width: 393, height: 852), name: "live-result", dark: false)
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
        XCTAssertEqual(v.title, "Qualified for 10G")
        XCTAssertFalse(v.findings.contains { $0.severity != .pass && $0.category != .info }, "\(v.findings)")
        try shoot(NavigationStack { LineQualityScreen(model: m) }, size: CGSize(width: 393, height: 852), name: "ios-qualified", dark: false)
    }
}
