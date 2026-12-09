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
        ViewHost.smoke(LineQualityView().padding(), width: 460,
                       prefs: ["lineTest.host": "10.0.0.10", "lineTest.target": "5G", "lineTest.minutes": 5])
    }

    func testVerdictCardInEveryOutcome() {
        for link in [10_000, 1_000] {
            let m = measurements(link: link)
            let v = LineQualityVerdict.evaluate(m)
            ViewHost.smoke(LineVerdictCard(verdict: v, measurements: m).padding(), width: 460)
        }
        var clean = measurements()
        clean.upload = clean.download; clean.notes = []
        let v = LineQualityVerdict.evaluate(clean)
        ViewHost.smoke(LineVerdictCard(verdict: v, measurements: clean).padding(), width: 460)
    }

    func testModelReportTextAndErrorPath() {
        let model = LineQualityModel()
        XCTAssertEqual(model.report(host: "x"), "")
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
