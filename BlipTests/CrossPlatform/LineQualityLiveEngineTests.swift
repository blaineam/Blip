import XCTest
@testable import Blip

// Live engine check against a real iperf3 server, no views and no simulators, so it is safe
// to run on a host with a wired path (TEST_RUNNER_LT_LIVE_SERVER=host:port). It runs the real
// runner, evaluates the verdict, and prints it. TEST_RUNNER_LT_EXPECT=pass|hostLimited|marginal|fail
// turns the printed verdict into an assertion. Skipped when no server is given.
@MainActor
final class LineQualityLiveEngineTests: XCTestCase {
    func testLiveRunVerdict() throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["LT_LIVE_SERVER"], !server.isEmpty else { throw XCTSkip("LT_LIVE_SERVER not set") }
        let (host, port) = LineQualityModel.parse(server)
        let cfg = LineTestConfig(host: host, port: port, target: LineTarget(rawValue: env["LT_LIVE_TARGET"] ?? "10G") ?? .g10, streams: 4, duration: .quick)
        let m = try LineQualityRunner.run(cfg, cancel: LineCancelToken()) { _ in }
        let v = LineQualityVerdict.evaluate(m)
        print("LIVE-VERDICT overall=\(v.overall) title=\(v.title) down=\(m.download?.mbps ?? -1) up=\(m.upload?.mbps ?? -1) link=\(m.link?.speedMbps ?? -1) iface=\(m.link?.interface ?? "?")")
        for f in v.findings { print("LIVE-FINDING [\(f.severity)] \(f.code): \(f.message)") }
        if let expect = env["LT_EXPECT"], !expect.isEmpty {
            XCTAssertEqual(v.overall.rawValue, expect, "findings: \(v.findings.map { "\($0.code)=\($0.severity)" })")
        }
    }
}
