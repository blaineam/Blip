import XCTest
#if os(iOS)
@testable import BlipMobile
#else
@testable import Blip
#endif

// The shared card carries figures only. These tests pin what it contains and, more importantly,
// what it must never contain: server address, hostname, IP, MAC, interface name.

final class LineShareCardTests: XCTestCase {
    private let secretHost = "office-nas.local"
    private let secretIP = "10.0.0.10"

    private func sample(link: Int = 10_000, usbLimit: Int? = nil, wired: Bool = false) -> LineMeasurements {
        func tcp(_ mbps: Double) -> LineTCPResult {
            LineTCPResult(mbps: mbps, bytes: Int64(mbps * 1e6 / 8 * 30), streams: 4, retransmits: 0,
                          intervals: Array(repeating: mbps, count: 30), serverCPUPercent: 30, clientCPUCores: 1)
        }
        var m = LineMeasurements(
            target: .g10,
            link: LineLinkInfo(interface: "en7", medium: .ethernet, speedMbps: link, fullDuplex: true),
            latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 100), sent: 100),
            download: tcp(9_300), upload: tcp(9_100),
            udpDownload: LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: 1_000_000, lost: 0, jitterMs: 0.02, outOfOrder: 0, receiveBufferBytes: 8 << 20),
            udpUpload: LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: 1_000_000, lost: 0, jitterMs: 0.02, outOfOrder: 0, receiveBufferBytes: 8 << 20))
        m.hostUSBLimitMbps = usbLimit
        m.boundToWired = wired
        return m
    }

    private func card(_ m: LineMeasurements, label: String? = nil) -> LineShareCard {
        LineShareCard(measurements: m, verdict: LineQualityVerdict.evaluate(m), label: label,
                      date: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testContents() {
        let c = card(sample())
        XCTAssertEqual(c.verdictTitle, "Qualified for 10G")
        XCTAssertEqual(c.overall, .pass)
        XCTAssertEqual(c.targetLabel, "10G")
        XCTAssertEqual(c.downMbps ?? 0, 9_300, accuracy: 0.1)
        XCTAssertEqual(c.upMbps ?? 0, 9_100, accuracy: 0.1)
        XCTAssertEqual(c.linkSpeedMbps, 10_000)
        XCTAssertEqual(c.fullDuplex, true)
        XCTAssertEqual(c.latencyAvgMs ?? 0, 0.4, accuracy: 0.01)
        XCTAssertEqual(c.lossPercent, 0)
        XCTAssertEqual(c.downCurve.count, 30)
        XCTAssertTrue(c.text.contains("Qualified for 10G"))
        XCTAssertTrue(c.text.contains("9.30 Gbit/s"))
        XCTAssertTrue(c.text.contains("Blip"))
        XCTAssertNil(c.label)
    }

    func testNoServerAddressInterfaceOrMacEverAppears() {
        var m = sample()
        m.notes = ["UDP upload couldn't run: blocked"]
        m.link?.interface = "en7"
        // Force a link finding that names the interface so the replacement path is exercised.
        m.link?.speedMbps = 1_000
        let c = card(m, label: "Office run")
        let everything = ([c.text, c.verdictTitle, c.linkText ?? ""] + c.reasons).joined(separator: "\n")
        for forbidden in [secretHost, secretIP, "en7", "en0", "iperf3 server", "5201"] {
            XCTAssertFalse(everything.contains(forbidden), "card leaked \(forbidden)")
        }
        XCTAssertNil(everything.range(of: #"([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}"#, options: .regularExpression), "MAC address in card")
        XCTAssertNil(everything.range(of: #"\b\d{1,3}(\.\d{1,3}){3}\b"#, options: .regularExpression), "IP address in card")
        XCTAssertTrue(c.reasons.contains { $0.contains("negotiated") }, "link finding should remain as a reason")
    }

    func testLabelIsTrimmedCappedAndOptional() {
        XCTAssertNil(card(sample(), label: "   ").label)
        XCTAssertEqual(card(sample(), label: "  Office run ").label, "Office run")
        XCTAssertEqual(card(sample(), label: String(repeating: "x", count: 100)).label?.count, LineShareCard.maxLabelLength)
        XCTAssertTrue(card(sample(), label: "Office run").text.contains("Office run"))
        XCTAssertFalse(card(sample()).text.contains("—  "), "no label means no dangling separator")
    }

    func testCurveIsThinnedForLongRuns() {
        var m = sample()
        m.download?.intervals = (0..<300).map(Double.init)
        let c = card(m)
        XCTAssertEqual(c.downCurve.count, LineShareCard.maxCurvePoints)
        XCTAssertEqual(c.downCurve.first, 0)
        XCTAssertEqual(c.downCurve.last, 299)
    }

    func testWorstLossAcrossPingAndUDP() {
        var m = sample()
        m.udpUpload?.lost = 5_000     // 0.5% of 1M
        XCTAssertEqual(card(m).lossPercent ?? 0, 0.4975, accuracy: 0.01)
    }

    func testMissingPhasesAreOmittedNotZero() {
        var m = sample()
        m.upload = nil; m.latency = nil; m.udpDownload = nil; m.udpUpload = nil; m.link = nil
        let c = card(m)
        XCTAssertNil(c.upMbps); XCTAssertNil(c.latencyAvgMs); XCTAssertNil(c.lossPercent); XCTAssertNil(c.linkText)
        XCTAssertFalse(c.text.contains("Upload:"))
        XCTAssertFalse(c.text.contains("Latency:"))
    }

    func testHostLimitedCardCarriesTheReason() {
        var m = sample(link: 1_000, usbLimit: 480, wired: true)
        m.download?.mbps = 380; m.upload?.mbps = 360
        let c = card(m)
        XCTAssertEqual(c.overall, .hostLimited)
        XCTAssertTrue(c.wiredAdapter)
        XCTAssertTrue(c.reasons.contains { $0.contains("USB") })
    }

    @MainActor
    func testRendersAPNG() throws {
        let png = LineShareRenderer.png(card(sample(), label: "Office run"))
        let data = try XCTUnwrap(png)
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        XCTAssertGreaterThan(data.count, 2_000)
    }
}
