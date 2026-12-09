import XCTest
import SwiftUI
@testable import Blip

// The Line Test screen and verdict card render in every state without a window ever being shown.

@MainActor
final class LineQualityRenderTests: XCTestCase {
    private func measurements(link: Int = 10_000) -> LineMeasurements {
        LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en7", medium: .ethernet, speedMbps: link, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 100), sent: 100),
            download: LineTCPResult(mbps: 8_700, bytes: 32_000_000_000, streams: 4, retransmits: 0,
                                    intervals: Array(repeating: 8_700, count: 30), serverCPUPercent: 50, clientCPUCores: 1),
            upload: LineTCPResult(mbps: 5_800, bytes: 21_000_000_000, streams: 4, retransmits: nil,
                                  intervals: Array(repeating: 5_800, count: 30), serverCPUPercent: 99, clientCPUCores: 1),
            udpDownload: LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: 400_000, lost: 0, jitterMs: 0.03, outOfOrder: 0, receiveBufferBytes: 8 << 20),
            udpUpload: nil, notes: ["UDP upload couldn't run: blocked"])
    }

    func testScreenIdle() {
        let defaults = UserDefaults(suiteName: "linetest.render.\(UUID().uuidString)")!
        defaults.set("10.0.0.10", forKey: "lineTest.host"); defaults.set("5G", forKey: "lineTest.target"); defaults.set(5, forKey: "lineTest.minutes")
        defaults.set(["10.0.0.10", "router.lan"], forKey: "lineTest.recent")
        let model = LineQualityModel(defaults: defaults)
        XCTAssertTrue(model.canStart)
        XCTAssertEqual(model.target, .g5)
        XCTAssertEqual(model.recent.count, 2)
        ViewHost.smoke(LineQualityView(model: model).padding(), width: 520)
        ViewHost.smoke(LineTestSection(model: model, onOpenWindow: {}).padding(), width: 260)
        ViewHost.smoke(LineTestWindowView(model: model), width: 560)
    }

    func testVerdictCardInEveryOutcome() {
        for link in [10_000, 1_000] {
            let m = measurements(link: link)
            let v = LineQualityVerdict.evaluate(m)
            ViewHost.smoke(LineResultView(verdict: v, measurements: m).padding(), width: 520)
        }
        var clean = measurements()
        clean.upload = clean.download; clean.notes = []
        let v = LineQualityVerdict.evaluate(clean)
        ViewHost.smoke(LineResultView(verdict: v, measurements: clean).padding(), width: 520)
    }

    func testShareCardView() {
        let m = measurements()
        let c = LineShareCard(measurements: m, verdict: LineQualityVerdict.evaluate(m), label: "Office run")
        ViewHost.smoke(LineShareCardView(card: c), width: 720)
    }

    func testRecentServersAreRememberedDedupedAndCapped() {
        let defaults = UserDefaults(suiteName: "linetest.recent.\(UUID().uuidString)")!
        let model = LineQualityModel(defaults: defaults)
        for i in 0..<8 { model.remember("srv\(i).lan") }
        model.remember("  srv5.lan ")
        XCTAssertEqual(model.recent.count, LineQualityModel.recentLimit)
        XCTAssertEqual(model.recent.first, "srv5.lan")
        XCTAssertEqual(Set(model.recent).count, model.recent.count, "deduped")
        XCTAssertEqual(LineQualityModel(defaults: defaults).recent, model.recent, "persisted")
    }

    func testModelCardAndErrorPath() {
        let defaults = UserDefaults(suiteName: "linetest.err.\(UUID().uuidString)")!
        let model = LineQualityModel(defaults: defaults)
        XCTAssertNil(model.card)
        XCTAssertFalse(model.canStart)
        var cfg = LineTestConfig(host: "127.0.0.1", port: 1)        // nothing listens → connect error, no verdict
        cfg.latencyCount = 2; cfg.latencyIntervalMs = 1
        model.start(cfg)
        let done = expectation(description: "failed")
        Task { @MainActor in
            for _ in 0..<100 where model.running { try? await Task.sleep(nanoseconds: 100_000_000) }
            done.fulfill()
        }
        wait(for: [done], timeout: 15)
        XCTAssertFalse(model.running)
        XCTAssertNotNil(model.errorText)
        XCTAssertNil(model.verdict)
    }
}
