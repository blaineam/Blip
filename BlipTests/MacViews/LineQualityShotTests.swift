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
}
