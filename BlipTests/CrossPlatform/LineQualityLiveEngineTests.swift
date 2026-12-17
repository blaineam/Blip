#if os(macOS)
// Mac only: it starts a real `iperf3 -s` process, and the iOS test bundle (which compiles this folder too) has neither
// the Blip module nor Process.
import XCTest
@testable import Blip

// The real Line Quality runner and verdict against a real, stock `iperf3 -s`, with no attached
// hardware: the server is started here on 127.0.0.1, a clean virtual link with no negotiated media.
// The QA gate needs nothing else. Run it inside the Hank/Tart guest (no UI, no simulator).
//
// iperf3 is found through TEST_RUNNER_LT_IPERF3, then the usual install locations and PATH. The
// hermetic tests fail (not skip) when TEST_RUNNER_LT_HERMETIC=1 and none is found, so the gate
// can't pass by accident on a machine without it.
//
// testOptionalLiveServer is a manual check against a server you name
// (TEST_RUNNER_LT_LIVE_SERVER=host:port, TEST_RUNNER_LT_EXPECT=pass|hostLimited|marginal|fail). It SKIPS
// when no server is named: it is never part of the gate.
@MainActor
final class LineQualityLiveEngineTests: XCTestCase {
    nonisolated(unsafe) private var server: Process?

    override func tearDown() {
        server?.terminate()
        server?.waitUntilExit()
        server = nil
        super.tearDown()
    }

    private func iperf3Path() -> String? {
        let env = ProcessInfo.processInfo.environment
        var candidates: [String] = []
        if let p = env["LT_IPERF3"], !p.isEmpty { candidates.append(p) }
        candidates += ["/opt/homebrew/bin/iperf3", "/usr/local/bin/iperf3", "/usr/bin/iperf3",
                       NSHomeDirectory() + "/qa/iperf3/iperf3"]
        candidates += (env["PATH"] ?? "").split(separator: ":").map { "\($0)/iperf3" }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Starts a stock iperf3 server on a free loopback port and returns the port.
    private func startLoopbackServer() throws -> Int {
        guard let exe = iperf3Path() else {
            if ProcessInfo.processInfo.environment["LT_HERMETIC"] != nil {
                XCTFail("LT_HERMETIC is set but no iperf3 was found")
            }
            throw XCTSkip("iperf3 not installed (set TEST_RUNNER_LT_HERMETIC=1 to require it)")
        }
        let port = 20000 + Int.random(in: 0..<20000)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["-s", "-B", "127.0.0.1", "-p", String(port)]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        server = p
        // Wait for it to listen, then let the probe connection's abort settle.
        for _ in 0..<50 {
            let s = socket(AF_INET, SOCK_STREAM, 0)
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = in_port_t(port).bigEndian
            a.sin_addr.s_addr = inet_addr("127.0.0.1")
            let ok = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            } == 0
            close(s)
            if ok {
                Thread.sleep(forTimeInterval: 1.5)
                return port
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("iperf3 never listened on \(port)")
        throw XCTSkip("no server")
    }

    private func run(_ port: Int, target: LineTarget) throws -> (LineMeasurements, LineVerdict) {
        let cfg = LineTestConfig(host: "127.0.0.1", port: port, target: target, streams: 4, duration: .quick)
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { _ in }
        return (m, LineQualityVerdict.evaluate(m))
    }

    private func describe(_ m: LineMeasurements, _ v: LineVerdict) -> String {
        var s = "overall=\(v.overall) title=\(v.title) down=\(m.download?.mbps ?? -1) up=\(m.upload?.mbps ?? -1) link=\(String(describing: m.link))\n"
        for f in v.findings { s += "  [\(f.severity)] \(f.code): \(f.message)\n" }
        return s
    }

    /// A clean virtual link at a target it honestly reaches: Qualified, link unknown (not Wi-Fi, not a failure).
    func testLoopbackCleanLineQualifiesAtOneGig() throws {
        let port = try startLoopbackServer()
        let (m, v) = try run(port, target: .g1)
        let text = describe(m, v)
        print("LIVE-VERDICT " + text)
        XCTAssertEqual(v.overall, .pass, text)
        XCTAssertEqual(v.title, "Qualified for 1G", text)
        try assertLinkUnknownButNotWiFi(m, v, text)
    }

    /// The 10G floor on loopback: Qualified when this machine reaches 8.46 Gbit/s over loopback, otherwise a
    /// host limit (the line is clean), never a failing cable. The case seen is printed.
    func testLoopbackCleanLineAtTenGig() throws {
        let port = try startLoopbackServer()
        let (m, v) = try run(port, target: .g10)
        let text = describe(m, v)
        print("LIVE-VERDICT " + text)
        try assertLinkUnknownButNotWiFi(m, v, text)
        let down = m.download?.mbps ?? 0, up = m.upload?.mbps ?? 0
        if down >= 8460, up >= 8460 {
            print("CASE: loopback reached the 10G floor (\(Int(down))/\(Int(up)) Mbit/s)")
            XCTAssertEqual(v.overall, .pass, text)
            XCTAssertEqual(v.title, "Qualified for 10G", text)
        } else {
            print("CASE: loopback reached only \(Int(down))/\(Int(up)) Mbit/s here; asserting host-limited")
            XCTAssertEqual(v.overall, .hostLimited, text)
        }
    }

    private func assertLinkUnknownButNotWiFi(_ m: LineMeasurements, _ v: LineVerdict, _ text: String) throws {
        let link = try XCTUnwrap(m.link, text)
        XCTAssertNotEqual(link.medium, .wifi, text)
        XCTAssertNil(link.speedMbps, text)
        XCTAssertNil(v.findings.first { $0.code == "link.medium" }, text)
        for f in v.findings where f.code.hasPrefix("link.") {
            XCTAssertEqual(f.severity, .pass, text)
        }
        for prefix in ["tcp.retransmits", "udp.loss", "udp.jitter", "stability", "latency"] {
            let fs = v.findings.filter { $0.code.hasPrefix(prefix) }
            XCTAssertFalse(fs.isEmpty, "no \(prefix) finding\n\(text)")
            for f in fs { XCTAssertEqual(f.severity, .pass, text) }
        }
    }

    /// Manual only: skips unless a server is named. Never part of the QA gate.
    func testOptionalLiveServer() throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["LT_LIVE_SERVER"], !server.isEmpty else { throw XCTSkip("LT_LIVE_SERVER not set (manual check)") }
        let (host, port) = LineQualityModel.parse(server)
        let cfg = LineTestConfig(host: host, port: port, target: LineTarget(rawValue: env["LT_LIVE_TARGET"] ?? "10G") ?? .g10, streams: 4, duration: .quick)
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { _ in }
        let v = LineQualityVerdict.evaluate(m)
        print("LIVE-VERDICT " + describe(m, v))
        if let expect = env["LT_EXPECT"], !expect.isEmpty {
            XCTAssertEqual(v.overall.rawValue, expect, describe(m, v))
        }
    }
}
#endif
