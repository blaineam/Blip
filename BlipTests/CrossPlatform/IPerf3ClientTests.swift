import XCTest
#if os(iOS)
@testable import BlipMobile
#else
@testable import Blip
#endif

// The iperf3 client against an in-process mock of the server side of the protocol on 127.0.0.1
// (no network leaves the machine): TCP both ways, UDP loss/jitter both ways, busy/denied, cancel.

final class IPerf3ClientTests: XCTestCase {
    private func params(_ port: Int, udp: Bool = false, reverse: Bool = false, seconds: Int = 2) -> IPerf3Params {
        var p = IPerf3Params(host: "127.0.0.1", port: port)
        p.udp = udp; p.reverse = reverse; p.seconds = seconds; p.streams = 2; p.udpBitsPerSecond = 20e6
        return p
    }

    func testTCPUploadCountsBytesAndSeesServerResults() throws {
        let server = try MockIPerf3Server(); defer { server.stop() }
        let r = try IPerf3Client(params(server.port)).run()
        XCTAssertEqual(r.streams, 2)
        XCTAssertGreaterThan(r.bytes, 1_000_000)
        XCTAssertEqual(r.intervals.count, 2)
        XCTAssertGreaterThan(r.mbps, 10)
        XCTAssertEqual(r.serverCPUPercent, 12.5)
        XCTAssertNotNil(r.retransmits, "client's own TCP stack reports retransmits on upload")
        XCTAssertEqual(server.lastParams?["parallel"] as? Int, 2)
        XCTAssertEqual(server.lastParams?["tcp"] as? Bool, true)
        XCTAssertNil(server.lastParams?["reverse"])
    }

    func testTCPDownloadTakesRetransmitsFromServerReport() throws {
        let server = try MockIPerf3Server(serverRetransmits: 7); defer { server.stop() }
        let r = try IPerf3Client(params(server.port, reverse: true)).run()
        XCTAssertGreaterThan(r.bytes, 1_000_000)
        XCTAssertEqual(r.retransmits, 14, "7 per stream × 2")
        XCTAssertEqual(server.lastParams?["reverse"] as? Bool, true)
    }

    func testUDPUploadUsesServerReceiverStats() throws {
        let server = try MockIPerf3Server(udpReportLostPerStream: 3); defer { server.stop() }
        let r = try IPerf3Client(params(server.port, udp: true)).run()
        XCTAssertEqual(r.udpLost, 6)
        XCTAssertGreaterThan(r.udpPackets, 100)
        XCTAssertEqual(r.udpJitterMs, 0.25, accuracy: 0.001)
        XCTAssertEqual(server.lastParams?["udp"] as? Bool, true)
        XCTAssertEqual(server.lastParams?["bandwidth"] as? Int, 10_000_000, "20 Mbit/s split over 2 streams")
        XCTAssertGreaterThan(server.udpDatagramsReceived, 100)
    }

    func testUDPDownloadMeasuresLossAndJitterItself() throws {
        let server = try MockIPerf3Server(udpDropEvery: 50); defer { server.stop() }
        let r = try IPerf3Client(params(server.port, udp: true, reverse: true)).run()
        XCTAssertGreaterThan(r.udpPackets, 100)
        XCTAssertGreaterThan(r.udpLost, 0)
        let pct = Double(r.udpLost) / Double(r.udpLost + r.udpPackets) * 100
        XCTAssertEqual(pct, 2, accuracy: 0.8)
    }

    func testBusyServerMapsToBusy() throws {
        let server = try MockIPerf3Server(firstState: -1); defer { server.stop() }
        XCTAssertThrowsError(try IPerf3Client(params(server.port)).run()) {
            XCTAssertEqual($0 as? IPerf3Error, .busy)
        }
    }

    func testServerErrorState() throws {
        let server = try MockIPerf3Server(firstState: -2); defer { server.stop() }
        XCTAssertThrowsError(try IPerf3Client(params(server.port)).run()) {
            XCTAssertEqual($0 as? IPerf3Error, .serverError)
        }
    }

    func testUnreachableHostThrowsConnectFailed() {
        var p = IPerf3Params(host: "127.0.0.1", port: 1)   // nothing listens
        p.seconds = 1
        XCTAssertThrowsError(try IPerf3Client(p).run()) {
            guard case .connectFailed = $0 as? IPerf3Error else { return XCTFail("\($0)") }
        }
    }

    func testCancelStopsTheRunPromptly() throws {
        let server = try MockIPerf3Server(); defer { server.stop() }
        let token = LineCancelToken()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { token.cancel() }
        let t0 = Date()
        XCTAssertThrowsError(try IPerf3Client(params(server.port, seconds: 30), cancel: token).run()) {
            XCTAssertEqual($0 as? IPerf3Error, .cancelled)
        }
        XCTAssertLessThan(Date().timeIntervalSince(t0), 5)
    }

    func testRunnerEndToEndAgainstMockProducesAVerdict() throws {
        let server = try MockIPerf3Server(); defer { server.stop() }
        var cfg = LineTestConfig(host: "127.0.0.1", port: server.port, target: .g1, streams: 2,
                                 duration: .phases(tcp: 2, udp: 2))
        cfg.latencyCount = 5; cfg.latencyIntervalMs = 1
        let seen = PhaseLog()
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { seen.add($0.phase) }
        XCTAssertEqual(m.latency?.sent, 5)
        XCTAssertEqual(m.link?.interface, "lo0")
        XCTAssertEqual(m.download?.streams, 2)
        XCTAssertGreaterThan(m.upload?.bytes ?? 0, 0)
        XCTAssertNotNil(m.udpDownload); XCTAssertNotNil(m.udpUpload)
        XCTAssertEqual(Set(seen.all), Set(LinePhase.allCases))
        // Loopback hits the 1G target easily; the verdict must exist and carry findings.
        let v = LineQualityVerdict.evaluate(m)
        XCTAssertFalse(v.findings.isEmpty)
    }

    /// A stock iperf3 server refuses connections for a beat after each test; the runner must ride it out.
    func testRunnerRetriesConnectionsRefusedBetweenTests() throws {
        let server = try MockIPerf3Server(refuseAfterTest: 0.8); defer { server.stop() }
        var cfg = LineTestConfig(host: "127.0.0.1", port: server.port, target: .g1, streams: 1,
                                 duration: .phases(tcp: 1, udp: 1))
        cfg.latencyCount = 2; cfg.latencyIntervalMs = 1
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { _ in }
        XCTAssertNotNil(m.download); XCTAssertNotNil(m.upload)
        XCTAssertNotNil(m.udpDownload); XCTAssertNotNil(m.udpUpload)
        XCTAssertTrue(m.notes.isEmpty, "\(m.notes)")
    }

    func testRefusedIsNotRetriedBeforeTheServerHasAnswered() {
        XCTAssertFalse(LineQualityRunner.isTransient(.connectFailed(String(cString: strerror(ECONNREFUSED))), retryRefused: false))
        XCTAssertTrue(LineQualityRunner.isTransient(.connectFailed(String(cString: strerror(ECONNREFUSED))), retryRefused: true))
        // A connection queued on the listener when iperf3 closes it is reset (seen on a loaded guest).
        XCTAssertTrue(LineQualityRunner.isTransient(.connectFailed(String(cString: strerror(ECONNRESET))), retryRefused: true))
        XCTAssertFalse(LineQualityRunner.isTransient(.connectFailed(String(cString: strerror(ECONNRESET))), retryRefused: false))
        XCTAssertTrue(LineQualityRunner.isTransient(.busy, retryRefused: false))
        XCTAssertFalse(LineQualityRunner.isTransient(.timedOut, retryRefused: true))
    }

    func testRunnerRecordsUDPFailureAsNoteNotError() throws {
        let server = try MockIPerf3Server(failUDP: true); defer { server.stop() }
        var cfg = LineTestConfig(host: "127.0.0.1", port: server.port, target: .g1, streams: 1,
                                 duration: .phases(tcp: 1, udp: 1))
        cfg.latencyCount = 2; cfg.latencyIntervalMs = 1
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { _ in }
        XCTAssertNil(m.udpDownload); XCTAssertNil(m.udpUpload)
        XCTAssertEqual(m.notes.count, 2)
        XCTAssertNotNil(m.download)
    }
}

private final class PhaseLog: @unchecked Sendable {
    private let lock = NSLock(); private var items: [LinePhase] = []
    func add(_ p: LinePhase) { lock.lock(); items.append(p); lock.unlock() }
    var all: [LinePhase] { lock.lock(); defer { lock.unlock() }; return items }
}
