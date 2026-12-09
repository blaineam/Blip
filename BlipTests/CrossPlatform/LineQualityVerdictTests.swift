import XCTest
#if os(iOS)
@testable import BlipMobile
#else
@testable import Blip
#endif

// Line-quality verdict: every rule and boundary. Mirrors desktop/crates/core/src/linetest/verdict.rs.

final class LineQualityVerdictTests: XCTestCase {
    private func link(_ speed: Int? = 10_000, full: Bool? = true, medium: LineLinkInfo.Medium = .ethernet) -> LineLinkInfo {
        LineLinkInfo(interface: "en7", medium: medium, speedMbps: speed, fullDuplex: full)
    }
    private func tcp(_ mbps: Double = 9_300, retrans: Int? = 0, seconds: Int = 30, intervals: [Double]? = nil,
                     serverCPU: Double? = 40, clientCores: Double? = 1.0, streams: Int = 4) -> LineTCPResult {
        let bytes = Int64(mbps * 1e6 / 8 * Double(seconds))
        return LineTCPResult(mbps: mbps, bytes: bytes, streams: streams, retransmits: retrans,
                             intervals: intervals ?? Array(repeating: mbps, count: seconds),
                             serverCPUPercent: serverCPU, clientCPUCores: clientCores)
    }
    private func udp(loss: Int = 0, packets: Int = 1_000_000, jitter: Double = 0.02) -> LineUDPResult {
        LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: packets, lost: loss, jitterMs: jitter,
                      outOfOrder: 0, receiveBufferBytes: 8 << 20)
    }
    private func clean(target: LineTarget = .g10) -> LineMeasurements {
        LineMeasurements(target: target, link: link(Int(target.mbps)),
                         latency: LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 100), sent: 100),
                         download: tcp(), upload: tcp(), udpDownload: udp(), udpUpload: udp())
    }
    private func finding(_ v: LineVerdict, _ code: String) -> LineFinding? { v.findings.first { $0.code == code } }

    func testTargetsAndThresholds() {
        XCTAssertEqual(LineTarget.g10.throughputPass, 8_460, accuracy: 0.5)
        XCTAssertEqual(LineTarget.g5.throughputPass, 4_230, accuracy: 0.5)
        XCTAssertEqual(LineTarget.g2_5.throughputPass, 2_115, accuracy: 0.5)
        XCTAssertEqual(LineTarget.g1.throughputPass, 846, accuracy: 0.5)
        XCTAssertEqual(LineTarget.g10.udpOfferedMbps, 500)
        XCTAssertEqual(LineTarget.g2_5.udpOfferedMbps, 500)
        XCTAssertEqual(LineTarget.g1.udpOfferedMbps, 400)
    }

    func testCleanRunQualifies() {
        let v = LineQualityVerdict.evaluate(clean())
        XCTAssertEqual(v.overall, .pass)
        XCTAssertEqual(v.title, "Qualified for 10G")
        XCTAssertTrue(v.findings.allSatisfy { $0.severity == .pass })
    }

    func testNegotiatedBelowTargetFailsTheLine() {
        var m = clean(); m.link = link(1_000)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(v.overall, .fail)
        XCTAssertEqual(finding(v, "link.speed")?.severity, .fail)
        XCTAssertEqual(finding(v, "link.speed")?.category, .link)
    }

    func testHalfDuplexFails() {
        var m = clean(); m.link = link(10_000, full: false)
        XCTAssertEqual(LineQualityVerdict.evaluate(m).overall, .fail)
    }

    func testWifiWarnsAndUnknownSpeedIsInfo() {
        var m = clean(); m.link = link(nil, full: nil, medium: .wifi)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "link.medium")?.severity, .warn)
        XCTAssertEqual(v.overall, .marginal)
        m.link = link(nil, full: nil, medium: .unknown)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "link.speed")?.category, .info)
    }

    func testRetransmitBoundaries() {
        // 9.3 Gbit/s × 30 s ≈ 34.9 GB ≈ 24.1 M segments.
        var m = clean()
        let segments = Int(Double(m.download!.bytes) / 1448)
        m.download = tcp(retrans: Int(Double(segments) * 0.0005))
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "tcp.retransmits.down")?.severity, .pass)
        m.download = tcp(retrans: Int(Double(segments) * 0.002))
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "tcp.retransmits.down")?.severity, .warn)
        m.download = tcp(retrans: Int(Double(segments) * 0.02))
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "tcp.retransmits.down")?.severity, .fail)
        XCTAssertEqual(v.overall, .fail)
    }

    func testUnknownRetransmitsAreNotZero() {
        var m = clean(); m.upload = tcp(retrans: nil)
        let f = finding(LineQualityVerdict.evaluate(m), "tcp.retransmits.up")
        XCTAssertEqual(f?.category, .info)
    }

    func testStabilityStallsAndFlaps() {
        var m = clean()
        var iv = Array(repeating: 9_300.0, count: 30); iv[10] = 3_000
        m.download = tcp(intervals: iv)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "stability.down")?.severity, .pass, "one slow second is host noise")
        iv[11] = 3_000
        m.download = tcp(intervals: iv)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "stability.down")?.severity, .warn)
        iv[12] = 3_000
        m.download = tcp(intervals: iv)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "stability.down")?.severity, .fail)
        var crater = Array(repeating: 9_300.0, count: 30); crater[20] = 100
        m.download = tcp(intervals: crater)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "stability.down")?.severity, .fail)
        // The 2 s ramp is ignored.
        var ramp = Array(repeating: 9_300.0, count: 30); ramp[0] = 100; ramp[1] = 2_000
        m.download = tcp(intervals: ramp)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "stability.down")?.severity, .pass)
    }

    func testLatencyLossAndTail() {
        var m = clean()
        m.latency = LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 99), sent: 100)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "latency.loss")?.severity, .pass, "one stray ping is noise")
        m.latency = LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 98), sent: 100)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "latency.loss")?.severity, .warn)
        m.latency = LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 95), sent: 100)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "latency.loss")?.severity, .fail)
        m.latency = LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 98) + [9, 9], sent: 100)
        XCTAssertNil(finding(LineQualityVerdict.evaluate(m), "latency.p99"))
        m.latency = LineLatencyStats.compute(samplesMs: Array(repeating: 0.4, count: 98) + [30, 30], sent: 100)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "latency.p99")?.severity, .warn)
    }

    func testUDPLossWithCleanTCPIsHostNotCable() {
        var m = clean(); m.udpUpload = udp(loss: 20_000)   // 2%
        let v = LineQualityVerdict.evaluate(m)
        let f = finding(v, "udp.loss.up")
        XCTAssertEqual(f?.category, .host)
        XCTAssertEqual(f?.severity, .pass, "a host-side UDP limit is a note, not a downgrade")
        XCTAssertEqual(v.overall, .pass)
    }

    func testUDPLossWithRetransmitsIsCable() {
        var m = clean()
        m.upload = tcp(retrans: 1_000_000)        // >1% of segments
        m.udpUpload = udp(loss: 5_000)            // 0.5%
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "udp.loss.up")?.category, .cable)
        XCTAssertEqual(finding(v, "udp.loss.up")?.severity, .fail)
        XCTAssertEqual(v.overall, .fail)
    }

    func testUDPLossBoundariesAndJitter() {
        var m = clean(); m.udpDownload = udp(loss: 50)      // 0.005%
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "udp.loss.down")?.severity, .pass)
        m.udpDownload = udp(loss: 500)                      // 0.05%
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "udp.loss.down")?.severity, .pass)
        m.udpDownload = udp(jitter: 1.5)
        XCTAssertEqual(finding(LineQualityVerdict.evaluate(m), "udp.jitter.down")?.severity, .pass)
        m.udpDownload = udp(jitter: 6)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "udp.jitter.down")?.severity, .warn)
        XCTAssertEqual(v.overall, .marginal)
    }

    /// The owner's 10G run against a Firewalla: 9.39/9.42 Gbit/s, 0 retransmits, UDP up 0.049% loss,
    /// jitter 0.009 ms, 10G full duplex. A perfect line: must read Qualified.
    func testOwnersCleanTenGigRunWithTinyUDPLossIsQualified() {
        var m = clean()
        m.udpUpload = LineUDPResult(offeredMbps: 500, achievedMbps: 500, packets: 1_000_000, lost: 490, jitterMs: 0.009,
                                    outOfOrder: 0, receiveBufferBytes: nil)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "udp.loss.up")?.severity, .pass)
        XCTAssertEqual(v.overall, .pass)
        XCTAssertFalse(v.findings.contains { $0.severity == .warn })
    }

    /// The owner's real case: download fine, upload 5.2 Gbit/s, no retransmits — NOT the cable.
    func testSlowUploadOnCleanLineIsHostLimited() {
        var m = clean(); m.upload = tcp(5_200, retrans: 0, serverCPU: 97)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(v.overall, .hostLimited)
        XCTAssertEqual(v.title, "Line clean, host-limited")
        let f = finding(v, "throughput.up")
        XCTAssertEqual(f?.category, .host)
        XCTAssertEqual(f?.severity, .fail)
        XCTAssertTrue(f!.message.contains("not the cable"))
        XCTAssertTrue(f!.message.contains("server's CPU"), "server CPU evidence is attached")
        XCTAssertEqual(finding(v, "throughput.down")?.severity, .pass)
    }

    func testClientCPUSaturationIsReported() {
        var m = clean(); m.download = tcp(4_000, clientCores: 3.9)
        XCTAssertTrue(finding(LineQualityVerdict.evaluate(m), "throughput.down")!.message.contains("this device's CPU"))
    }

    func testSlowBecauseLinkDownshiftedNamesTheLink() {
        var m = clean(); m.link = link(1_000); m.download = tcp(940)
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(v.overall, .fail)
        XCTAssertTrue(finding(v, "throughput.down")!.message.contains("negotiated"))
    }

    func testEachTargetPassesAtItsOwnThreshold() {
        for t in LineTarget.allCases {
            var m = clean(target: t)
            m.download = tcp(t.throughputPass + 1); m.upload = tcp(t.throughputPass + 1)
            XCTAssertEqual(LineQualityVerdict.evaluate(m).overall, .pass, "\(t)")
            m.download = tcp(t.throughputPass - 5)
            XCTAssertEqual(LineQualityVerdict.evaluate(m).overall, .hostLimited, "\(t)")
        }
    }

    func testNotesAreInfoNeverPass() {
        var m = clean(); m.udpUpload = nil; m.notes = ["UDP upload couldn't run: blocked"]
        let f = finding(LineQualityVerdict.evaluate(m), "note.0")
        XCTAssertEqual(f?.category, .info)
    }

    func testFindingsSortWorstFirst() {
        var m = clean(); m.link = link(1_000); m.udpUpload = udp(loss: 500)
        let sev = LineQualityVerdict.evaluate(m).findings.map(\.severity.rawValue)
        XCTAssertEqual(sev, sev.sorted(by: >))
    }

    func testLatencyStats() throws {
        let s = try XCTUnwrap(LineLatencyStats.compute(samplesMs: (1...100).map(Double.init), sent: 102))
        XCTAssertEqual(s.minMs, 1); XCTAssertEqual(s.maxMs, 100); XCTAssertEqual(s.p50Ms, 51, accuracy: 1)
        XCTAssertEqual(s.p99Ms, 100, accuracy: 1); XCTAssertEqual(s.jitterMs, 1, accuracy: 0.001)
        XCTAssertEqual(s.lost, 2); XCTAssertEqual(s.lossPercent, 2 / 102 * 100, accuracy: 0.01)
        XCTAssertNil(LineLatencyStats.compute(samplesMs: [], sent: 10))
    }

    func testLinkMediaDecoding() {
        // IFM_ETHER | IFM_10G_T | IFM_FDX, valid + active.
        let ten = LineLinkProbe.decode(active: 0x20 | 21 | 0x0010_0000, status: 3)
        XCTAssertEqual(ten, .init(medium: .ethernet, speedMbps: 10_000, fullDuplex: true, active: true))
        XCTAssertEqual(LineLinkProbe.decode(active: 0x20 | 22 | 0x0010_0000, status: 3).speedMbps, 2_500)
        XCTAssertEqual(LineLinkProbe.decode(active: 0x20 | 23, status: 3).speedMbps, 5_000)
        XCTAssertEqual(LineLinkProbe.decode(active: 0x20 | 16 | 0x0020_0000, status: 3).fullDuplex, false)
        XCTAssertEqual(LineLinkProbe.decode(active: 0x20 | 6, status: 3).speedMbps, 100)
        XCTAssertEqual(LineLinkProbe.decode(active: 0x80 | 3, status: 3).medium, .wifi)
        XCTAssertFalse(LineLinkProbe.decode(active: 0x20 | 16, status: 1).active)
    }

    func testMediaOfLoopbackAndMissingInterface() {
        XCTAssertNil(LineLinkProbe.media(of: "nonexistent9"))
        // lo0 answers SIOCGIFMEDIA on some OS versions and not others; if it does, it isn't Ethernet.
        if let m = LineLinkProbe.media(of: "lo0") { XCTAssertNotEqual(m.medium, .ethernet) }
    }

    func testLoopbackInterfaceLookup() {
        XCTAssertEqual(LineLinkProbe.interface(toward: "127.0.0.1"), "lo0")
    }

    func testPlanAndDurations() {
        XCTAssertEqual(LineDuration.quick.tcpSeconds, 10)
        XCTAssertEqual(LineDuration.sustained.tcpSeconds, 120)
        XCTAssertEqual(LineDuration.sustained.udpSeconds, 30)
        XCTAssertEqual(LineDuration.custom(seconds: 1_000).udpSeconds, 60)
        let plan = LineQualityRunner.plan(LineTestConfig(host: "x"))
        XCTAssertEqual(plan.map(\.0), LinePhase.allCases)
    }

    func testUDPReceiveStatsCountsLossReorderAndJitter() {
        var s = UDPReceiveStats()
        for c in [0, 1, 2, 4, 3, 5, 8] as [Int64] { s.record(count: c, sentSec: 100, sentUsec: 0, nowSec: 100.001) }
        XCTAssertEqual(s.received, 7)
        XCTAssertEqual(s.lost, 2)          // 6 and 7 never arrived (highest 8 → 9 expected, 7 received)
        XCTAssertEqual(s.outOfOrder, 1)
        XCTAssertEqual(s.jitter, 0, accuracy: 1e-9)
        s.record(count: 9, sentSec: 100, sentUsec: 0, nowSec: 100.017)   // transit jumps 16 ms
        XCTAssertEqual(s.jitter, 0.016 / 16, accuracy: 1e-6)
    }

    // MARK: - Wired interface + host USB limit (iPhone/iPad with a USB-C Ethernet adapter)

    func testUSBTableNamesLimitsPerModel() {
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone15,4"), 480)    // 15
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone15,5"), 480)    // 15 Plus
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone16,1"), 10_000) // 15 Pro
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone17,3"), 480)    // 16
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone17,2"), 10_000) // 16 Pro Max
        XCTAssertEqual(DeviceUSBLimit.mbps(forModel: "iPhone14,5"), 480)    // Lightning
        XCTAssertNil(DeviceUSBLimit.mbps(forModel: "iPhone99,1"))           // newer than the table: no guess
        XCTAssertNil(DeviceUSBLimit.mbps(forModel: "arm64"))                // simulator
        XCTAssertNil(DeviceUSBLimit.mbps(forModel: "iPad14,1"))
    }

    func testUSB2PhoneIsHostLimitedNotACableFailure() {
        // 1G adapter, 1G target, phone's USB 2.0 port caps the run near 380 Mbit/s: not the cable's fault.
        var m = clean(target: .g1)
        m.download = tcp(380); m.upload = tcp(360)
        m.hostUSBLimitMbps = 480; m.boundToWired = true
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(v.overall, .hostLimited)
        XCTAssertEqual(v.title, "Limited by this device's USB port")
        XCTAssertNotNil(finding(v, "host.usb"))
        XCTAssertEqual(finding(v, "throughput.down")?.category, .host)
        XCTAssertTrue(finding(v, "throughput.down")?.message.contains("USB") == true)
        XCTAssertFalse(v.findings.contains { $0.isLine && $0.severity == .fail })
    }

    func testUSB2PhoneOnA10GTargetCannotBlameTheCable() {
        // Adapter negotiated 1G on a 10G target: normally a cable fail, but a USB 2.0 phone can't tell.
        var m = clean(target: .g10)
        m.link = link(1_000)
        m.download = tcp(380); m.upload = tcp(360)
        m.hostUSBLimitMbps = 480; m.boundToWired = true
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertEqual(finding(v, "link.speed")?.category, .host)
        XCTAssertEqual(v.overall, .hostLimited)
    }

    func testRealLineFaultStillFailsOnAUSB2Phone() {
        var m = clean(target: .g1)
        m.download = tcp(380, retrans: 500_000); m.upload = tcp(360)
        m.hostUSBLimitMbps = 480; m.boundToWired = true
        XCTAssertEqual(LineQualityVerdict.evaluate(m).overall, .fail)
    }

    func testFastUSBHostLimitIsIgnored() {
        var m = clean(target: .g10)
        m.hostUSBLimitMbps = 10_000      // Pro-class port: not below the target, not a limit
        XCTAssertEqual(LineQualityVerdict.evaluate(m).overall, .pass)
        XCTAssertNil(finding(LineQualityVerdict.evaluate(m), "host.usb"))
    }

    func testBindingPinsSocketToTheInterface() {
        let idx = if_nametoindex("lo0")
        XCTAssertNotEqual(idx, 0)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        IPerf3Client.bind(fd, family: AF_INET, toInterface: idx)
        var got: UInt32 = 0; var len = socklen_t(4)
        XCTAssertEqual(getsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &got, &len), 0)
        XCTAssertEqual(got, idx)
        // Index 0 means "don't bind".
        let fd2 = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd2) }
        IPerf3Client.bind(fd2, family: AF_INET, toInterface: 0)
        var none: UInt32 = 99
        XCTAssertEqual(getsockopt(fd2, IPPROTO_IP, IP_BOUND_IF, &none, &len), 0)
        XCTAssertEqual(none, 0)
    }

    func testWiredLookupNeverCrashesWithoutAdapter() {
        // On a Mac/simulator without a wired link this is nil or a real interface; either way it returns.
        if let w = WiredInterface.find(timeout: 0.3) { XCTAssertFalse(w.name.isEmpty); XCTAssertNotEqual(w.index, 0) }
    }
}
