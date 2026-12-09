import Foundation

// Orchestrates a full line-quality run: link → latency → TCP down → TCP up → UDP down → UDP up.

enum LineDuration: Equatable, Sendable {
    case quick                 // ≈ 40 s: 10 s per TCP direction, 5 s per UDP direction
    case sustained             // 5 minutes
    case custom(seconds: Int)  // total run length
    case phases(tcp: Int, udp: Int)  // exact per-phase seconds (tests)

    var totalSeconds: Int {
        switch self { case .quick: return 40; case .sustained: return 300; case .custom(let s): return max(20, s); case .phases(let t, let u): return 2 * t + 2 * u }
    }
    /// Seconds per TCP direction and per UDP direction.
    var tcpSeconds: Int {
        if case .quick = self { return 10 }
        if case .phases(let t, _) = self { return t }
        return max(5, Int(Double(totalSeconds) * 0.4))
    }
    var udpSeconds: Int {
        if case .quick = self { return 5 }
        if case .phases(_, let u) = self { return u }
        return min(60, max(5, Int(Double(totalSeconds) * 0.1)))
    }
}

enum LinePhase: String, Sendable, CaseIterable {
    case link, latency, download, upload, udpDownload, udpUpload

    var title: String {
        switch self {
        case .link: return String(localized: "Checking the link")
        case .latency: return String(localized: "Latency")
        case .download: return String(localized: "Download")
        case .upload: return String(localized: "Upload")
        case .udpDownload: return String(localized: "UDP download")
        case .udpUpload: return String(localized: "UDP upload")
        }
    }
}

struct LineTestConfig: Equatable, Sendable {
    var host: String
    var port = 5201
    var target = LineTarget.g10
    var streams = 4
    var duration = LineDuration.quick
    var latencyCount = 100
    var latencyIntervalMs = 100
    /// Bind every socket to the wired (USB-C Ethernet) interface instead of following the routing
    /// table. On for iPhone and iPad, where Wi-Fi usually wins the route.
    var preferWired = false
    /// The device's own USB ceiling (Mbit/s), applied only when the run really is bound to a wired adapter.
    var hostUSBLimitMbps: Int?
}

struct LineProgress: Sendable {
    var phase: LinePhase
    /// 0...1 across the whole run.
    var fraction: Double
    /// Latest per-second total for TCP/UDP phases (Mbit/s); nil for link/latency.
    var liveMbps: Double?
}

enum LineQualityRunner {
    /// Pure scheduling: seconds each phase will take (used for the progress bar and tests).
    static func plan(_ c: LineTestConfig) -> [(LinePhase, Double)] {
        [(.link, 1), (.latency, Double(c.latencyCount * c.latencyIntervalMs) / 1000 + 1),
         (.download, Double(c.duration.tcpSeconds + 2)), (.upload, Double(c.duration.tcpSeconds + 2)),
         (.udpDownload, Double(c.duration.udpSeconds + 2)), (.udpUpload, Double(c.duration.udpSeconds + 2))]
    }

    static func run(_ c: LineTestConfig, cancel: LineCancelToken,
                    onProgress: @escaping @Sendable (LineProgress) -> Void) throws -> LineMeasurements {
        var m = LineMeasurements(target: c.target)
        let steps = plan(c)
        let total = steps.reduce(0) { $0 + $1.1 }
        var done = 0.0
        func cost(_ phase: LinePhase) -> Double { steps.first { $0.0 == phase }!.1 }
        func finish(_ phase: LinePhase) {
            done += steps.first { $0.0 == phase }!.1
            onProgress(LineProgress(phase: phase, fraction: min(1, done / total), liveMbps: nil))
        }

        // Link.
        onProgress(LineProgress(phase: .link, fraction: 0, liveMbps: nil))
        var bound: UInt32 = 0
        if c.preferWired {
            if let w = WiredInterface.find() {
                bound = w.index
                m.boundToWired = true
                m.hostUSBLimitMbps = c.hostUSBLimitMbps
                m.link = LineLinkProbe.info(forInterface: w.name)
            } else {
                m.notes.append(String(localized: "No wired network adapter was found, so the test used the default connection."))
            }
        }
        if m.link == nil { m.link = LineLinkProbe.info(toward: c.host) }
        finish(.link)

        // Latency.
        let latencyBase = done, latencyCost = cost(.latency)
        m.latency = try measureLatency(host: c.host, port: c.port, count: c.latencyCount, intervalMs: c.latencyIntervalMs, boundInterface: bound, cancel: cancel) { w in
            onProgress(LineProgress(phase: .latency, fraction: min(1, (latencyBase + latencyCost * w) / total), liveMbps: nil))
        }
        finish(.latency)

        let reached = ReachedFlag()
        func tcp(_ phase: LinePhase, reverse: Bool) throws -> LineTCPResult {
            var p = IPerf3Params(host: c.host, port: c.port)
            p.reverse = reverse; p.streams = c.streams; p.seconds = c.duration.tcpSeconds; p.boundInterface = bound
            let secs = Double(p.seconds), base = done, phaseCost = cost(phase)
            let r = try runWithRetry(p, cancel: cancel, retryRefused: reached.value) { sec, mbps in
                onProgress(LineProgress(phase: phase, fraction: min(1, (base + phaseCost * Double(sec) / secs) / total), liveMbps: mbps))
            }
            reached.value = true
            return LineTCPResult(mbps: r.mbps, bytes: r.bytes, streams: r.streams, retransmits: r.retransmits,
                                 intervals: r.intervals, serverCPUPercent: r.serverCPUPercent,
                                 clientCPUCores: r.clientCPUCores)
        }
        func udp(_ phase: LinePhase, reverse: Bool) -> LineUDPResult? {
            var p = IPerf3Params(host: c.host, port: c.port)
            p.udp = true; p.reverse = reverse; p.streams = 2; p.seconds = c.duration.udpSeconds; p.boundInterface = bound
            p.udpBitsPerSecond = c.target.udpOfferedMbps * 1e6
            let secs = Double(p.seconds), base = done, phaseCost = cost(phase)
            do {
                let r = try runWithRetry(p, cancel: cancel, retryRefused: reached.value) { sec, mbps in
                    onProgress(LineProgress(phase: phase, fraction: min(1, (base + phaseCost * Double(sec) / secs) / total), liveMbps: mbps))
                }
                return LineUDPResult(offeredMbps: c.target.udpOfferedMbps, achievedMbps: r.mbps, packets: r.udpPackets,
                                     lost: r.udpLost, jitterMs: r.udpJitterMs, outOfOrder: r.udpOutOfOrder,
                                     receiveBufferBytes: r.receiveBufferBytes)
            } catch IPerf3Error.cancelled {
                return nil
            } catch {
                m.notes.append(String(localized: "\(phase.title) couldn't run: \(error.localizedDescription)"))
                return nil
            }
        }

        m.download = try tcp(.download, reverse: true); finish(.download)
        try check(cancel)
        m.upload = try tcp(.upload, reverse: false); finish(.upload)
        try check(cancel)
        m.udpDownload = udp(.udpDownload, reverse: true); finish(.udpDownload)
        try check(cancel)
        m.udpUpload = udp(.udpUpload, reverse: false); finish(.udpUpload)
        try check(cancel)
        return m
    }

    private static func check(_ c: LineCancelToken) throws { if c.isCancelled { throw IPerf3Error.cancelled } }

    private final class ReachedFlag: @unchecked Sendable { var value = false }

    /// iperf3 serves one test at a time and needs a moment to reset between ours: a stock server
    /// answers "access denied" (busy) while a test is finishing and even REFUSES connections for a
    /// beat after one ends (it closes its listener while a test runs, and resets a connection that was
    /// already queued on it). Once the server has answered
    /// us once, both are retried for up to ~6 s; before that, a refusal means the server isn't there.
    static func runWithRetry(_ p: IPerf3Params, cancel: LineCancelToken, retryRefused: Bool = true,
                             progress: @escaping @Sendable (Int, Double) -> Void) throws -> IPerf3Result {
        var attempt = 0
        while true {
            do { return try IPerf3Client(p, cancel: cancel, progress: progress).run() }
            catch let e as IPerf3Error where attempt < 12 && isTransient(e, retryRefused: retryRefused) {
                attempt += 1
                for _ in 0..<5 { try check(cancel); usleep(100_000) }
            }
        }
    }

    static func isTransient(_ e: IPerf3Error, retryRefused: Bool) -> Bool {
        switch e {
        case .busy: return true
        // A connection that was already queued when the server closed its listener is RESET, not refused.
        case .connectFailed(let why):
            return retryRefused && (why == String(cString: strerror(ECONNREFUSED)) || why == String(cString: strerror(ECONNRESET)))
        default: return false
        }
    }

    /// 100 probes, 100 ms apart. ICMP echo where the platform allows it, TCP-connect time otherwise.
    static func measureLatency(host: String, port: Int, count: Int = 100, intervalMs: Int = 100,
                               boundInterface: UInt32 = 0,
                               cancel: LineCancelToken, progress: (Double) -> Void) throws -> LineLatencyStats? {
        // ICMP can't be pinned to an interface here, so a bound run times TCP connects instead.
        let icmp = boundInterface == 0 ? try? ICMPProbe.resolveIPv4(host) : nil
        var samples: [Double] = []
        for i in 0..<count {
            try check(cancel)
            let t0 = IPerf3Client.now()
            if let addr = icmp {
                if let r = try? ICMPProbe.probe(addr: addr, ttl: nil, sequence: UInt16(i), timeout: 1), r.reachedDestination {
                    samples.append(r.rttMs)
                }
            } else if let fd = try? IPerf3Client.connectTCP(host: host, port: port, timeout: 1, boundInterface: boundInterface) {
                samples.append((IPerf3Client.now() - t0) * 1000)
                close(fd)
            }
            progress(Double(i + 1) / Double(count))
            let spent = (IPerf3Client.now() - t0) * 1000
            if spent < Double(intervalMs) { usleep(UInt32((Double(intervalMs) - spent) * 1000)) }
        }
        return LineLatencyStats.compute(samplesMs: samples, sent: count)
    }
}
