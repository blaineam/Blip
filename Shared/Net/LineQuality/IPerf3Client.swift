import Foundation

// A from-scratch iperf3 client (protocol 3.x, no auth/TLS): Blip talks to any stock `iperf3 -s`
// on port 5201, so there is nothing to bundle and nothing for the App Store to object to.
// Plain BSD sockets on worker threads: Network.framework adds per-send overhead that matters at
// 10 Gbit/s, and BSD sockets expose TCP_CONNECTION_INFO (the client's own retransmit count, which
// is what an upload test needs — iperf3's server can't see the client's retransmits).
//
// Wire summary (see side-session spec LINE-QUALITY-SPEC.md, mirrored by the Rust core):
//   control TCP → 37-byte cookie; server state 9 → we send params JSON (4-byte BE length);
//   state 10 → open N data streams (each re-sends the cookie; UDP does a 4-byte hello);
//   states 1, 2 → run; we send state 4 (TEST_END) → state 13 → exchange results JSON → 14 → we send 16.

enum IPerf3Error: Error, LocalizedError, Equatable {
    case connectFailed(String)
    case busy
    case accessDenied
    case serverError
    case protocolError(String)
    case cancelled
    case timedOut

    var errorDescription: String? {
        switch self {
        case .connectFailed(let why): return String(localized: "Couldn't reach the iperf3 server: \(why)")
        case .busy: return String(localized: "The iperf3 server is busy with another test. Try again in a moment.")
        case .accessDenied: return String(localized: "The iperf3 server refused the test (access denied).")
        case .serverError: return String(localized: "The iperf3 server reported an error.")
        case .protocolError(let why): return String(localized: "Unexpected reply from the server: \(why)")
        case .cancelled: return String(localized: "Cancelled.")
        case .timedOut: return String(localized: "The iperf3 server stopped responding.")
        }
    }
}

struct IPerf3Params: Sendable {
    var host: String
    var port: Int = 5201
    var udp = false
    /// true = the server sends (a DOWNLOAD test from this device's point of view).
    var reverse = false
    var streams = 4
    var seconds = 10
    /// UDP only: total offered rate in bits per second, split across streams.
    var udpBitsPerSecond: Double = 0
    /// Interface index to bind every socket to (IP_BOUND_IF); 0 = let the routing table choose.
    var boundInterface: UInt32 = 0
    var blockLength: Int { udp ? 1448 : 131_072 }
}

struct IPerf3Result: Sendable {
    var bytes: Int64 = 0
    var seconds: Double = 0
    /// Total Mbit/s for each elapsed second, summed over streams.
    var intervals: [Double] = []
    var streams = 0
    /// Retransmitted segments; nil = not reported.
    var retransmits: Int?
    var serverCPUPercent: Double?
    var clientCPUCores: Double?
    // UDP receiver view (client's own measurement when reverse, the server's report when forward).
    var udpPackets = 0
    var udpLost = 0
    var udpJitterMs = 0.0
    var udpOutOfOrder: Int?
    var receiveBufferBytes: Int?

    var mbps: Double { seconds > 0 ? Double(bytes) * 8 / seconds / 1e6 : 0 }
}

/// Cancellation flag shared between the UI and the worker threads.
final class LineCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func cancel() { lock.lock(); flag = true; lock.unlock() }
}

private final class ByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var n: Int64 = 0
    func add(_ k: Int) { lock.lock(); n &+= Int64(k); lock.unlock() }
    var value: Int64 { lock.lock(); defer { lock.unlock() }; return n }
}

/// One UDP receive stream's loss/jitter accounting (RFC 1889 jitter, gaps in iperf3's counter).
struct UDPReceiveStats: Sendable {
    var received = 0
    var highest: Int64 = -1
    var outOfOrder = 0
    var jitter = 0.0            // seconds
    var lastTransit: Double?
    var lost: Int { max(0, Int(highest) + 1 - received) }

    mutating func record(count: Int64, sentSec: UInt32, sentUsec: UInt32, nowSec: Double) {
        received += 1
        if count > highest { highest = count } else { outOfOrder += 1 }
        let transit = nowSec - (Double(sentSec) + Double(sentUsec) / 1e6)
        if let last = lastTransit {
            let d = abs(transit - last)
            jitter += (d - jitter) / 16
        }
        lastTransit = transit
    }
}

final class IPerf3Client: @unchecked Sendable {
    private static let pCreateStreams: Int8 = 10
    private static let pParamExchange: Int8 = 9

    private let params: IPerf3Params
    private let cancel: LineCancelToken
    private let progress: (@Sendable (_ second: Int, _ mbps: Double) -> Void)?

    init(_ params: IPerf3Params, cancel: LineCancelToken = LineCancelToken(),
         progress: (@Sendable (_ second: Int, _ mbps: Double) -> Void)? = nil) {
        self.params = params; self.cancel = cancel; self.progress = progress
    }

    // MARK: socket helpers

    private func checkCancel() throws { if cancel.isCancelled { throw IPerf3Error.cancelled } }

    /// Pins a socket to one interface (the wired adapter) whatever the routing table prefers.
    static func bind(_ fd: Int32, family: Int32, toInterface index: UInt32) {
        guard index != 0 else { return }
        var i = index
        if family == AF_INET6 { setsockopt(fd, IPPROTO_IPV6, IPV6_BOUND_IF, &i, 4) }
        else { setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &i, 4) }
    }

    static func connectTCP(host: String, port: Int, bufferBytes: Int = 0, timeout: Double = 5, boundInterface: UInt32 = 0) throws -> Int32 {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &res)
        guard rc == 0, let first = res else { throw IPerf3Error.connectFailed(String(cString: gai_strerror(rc))) }
        defer { freeaddrinfo(res) }
        var lastErr: Int32 = ECONNREFUSED
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let ai = cur {
            let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if fd >= 0 {
                var one: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
                bind(fd, family: ai.pointee.ai_family, toInterface: boundInterface)
                if bufferBytes > 0 {
                    var b = Int32(bufferBytes)
                    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &b, 4)
                    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &b, 4)
                }
                // Non-blocking connect so a dead host fails in `timeout`, not 75 s.
                let flags = fcntl(fd, F_GETFL)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
                var ok = connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0
                if !ok && errno == EINPROGRESS {
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    if poll(&pfd, 1, Int32(timeout * 1000)) > 0 {
                        var err: Int32 = 0; var len = socklen_t(4)
                        getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
                        ok = err == 0
                        if !ok { lastErr = err }
                    } else { lastErr = ETIMEDOUT }
                } else if !ok { lastErr = errno }
                if ok {
                    _ = fcntl(fd, F_SETFL, flags)
                    return fd
                }
                close(fd)
            }
            cur = ai.pointee.ai_next
        }
        throw IPerf3Error.connectFailed(String(cString: strerror(lastErr)))
    }

    private static func setTimeouts(_ fd: Int32, seconds: Double) {
        var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    private func readExact(_ fd: Int32, _ n: Int, deadline: Double) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n)
        var got = 0
        while got < n {
            try checkCancel()
            let r = out.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, n - got, 0) }
            if r > 0 { got += r; continue }
            if r == 0 { throw IPerf3Error.protocolError(String(localized: "the server closed the connection")) }
            if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                if Self.now() > deadline { throw IPerf3Error.timedOut }
                continue
            }
            throw IPerf3Error.connectFailed(String(cString: strerror(errno)))
        }
        return out
    }

    private func writeAll(_ fd: Int32, _ bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            try checkCancel()
            let r = bytes.withUnsafeBytes { send(fd, $0.baseAddress! + sent, bytes.count - sent, 0) }
            if r > 0 { sent += r; continue }
            if r < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            throw IPerf3Error.connectFailed(String(cString: strerror(errno)))
        }
    }

    private func readState(_ fd: Int32, wait: Double = 30) throws -> Int8 {
        let b = try readExact(fd, 1, deadline: Self.now() + wait)
        return Int8(bitPattern: b[0])
    }

    private func sendJSON(_ fd: Int32, _ obj: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: obj)
        var msg = [UInt8](repeating: 0, count: 4)
        let n = UInt32(data.count).bigEndian
        withUnsafeBytes(of: n) { msg.replaceSubrange(0..<4, with: $0) }
        msg.append(contentsOf: data)
        try writeAll(fd, msg)
    }

    private func readJSON(_ fd: Int32) throws -> [String: Any] {
        let head = try readExact(fd, 4, deadline: Self.now() + 30)
        let n = Int(UInt32(bigEndian: head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
        guard n > 0, n < 1_000_000 else { throw IPerf3Error.protocolError(String(localized: "bad results length \(n)")) }
        let body = try readExact(fd, n, deadline: Self.now() + 30)
        guard let obj = try JSONSerialization.jsonObject(with: Data(body)) as? [String: Any] else {
            throw IPerf3Error.protocolError(String(localized: "results weren't a JSON object"))
        }
        return obj
    }

    static func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    private static func cpuSeconds() -> Double {
        var ru = rusage()
        getrusage(RUSAGE_SELF, &ru)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(ru.ru_utime) + s(ru.ru_stime)
    }

    private static func tcpRetransmits(_ fd: Int32) -> Int? {
        var info = tcp_connection_info()
        var len = socklen_t(MemoryLayout<tcp_connection_info>.size)
        guard getsockopt(fd, IPPROTO_TCP, TCP_CONNECTION_INFO, &info, &len) == 0 else { return nil }
        return Int(info.tcpi_txretransmitpackets)
    }

    private static func randomCookie() -> [UInt8] {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567".utf8)
        var c = (0..<36).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] }
        c.append(0)
        return c
    }

    // MARK: the test

    func run() throws -> IPerf3Result {
        let cookie = Self.randomCookie()
        let control = try Self.connectTCP(host: params.host, port: params.port, boundInterface: params.boundInterface)
        var dataFDs: [Int32] = []
        defer { close(control); dataFDs.forEach { close($0) } }
        Self.setTimeouts(control, seconds: 1)

        try writeAll(control, cookie)
        let first = try readState(control, wait: 10)
        switch first {
        case Self.pParamExchange: break
        case -1: throw IPerf3Error.busy            // ACCESS_DENIED: iperf3 answers a 2nd client like this
        case -2: throw IPerf3Error.serverError
        default: throw IPerf3Error.protocolError(String(localized: "state \(Int(first)) instead of PARAM_EXCHANGE"))
        }

        var p: [String: Any] = [
            params.udp ? "udp" : "tcp": true,
            "omit": 0, "time": params.seconds, "parallel": params.streams,
            "len": params.blockLength, "pacing_timer": 1000, "client_version": "3.17",
        ]
        if params.reverse { p["reverse"] = true }
        if params.udp { p["bandwidth"] = Int(params.udpBitsPerSecond / Double(params.streams)) }
        try sendJSON(control, p)

        var state = try readState(control, wait: 15)
        guard state == Self.pCreateStreams else {
            throw state == -1 ? IPerf3Error.busy : IPerf3Error.protocolError(String(localized: "state \(Int(state)) instead of CREATE_STREAMS"))
        }

        // Data streams.
        let buffer = 4 << 20
        var rcvBuf: Int?
        for _ in 0..<params.streams {
            try checkCancel()
            if params.udp {
                let fd = try Self.connectUDP(host: params.host, port: params.port, buffer: 8 << 20, boundInterface: params.boundInterface)
                dataFDs.append(fd)
                rcvBuf = rcvBuf ?? Self.granted(fd, SO_RCVBUF)
                var hello: [UInt8] = [0x39, 0x38, 0x37, 0x36]
                _ = send(fd, &hello, 4, 0)
                var reply = [UInt8](repeating: 0, count: 4)
                Self.setTimeouts(fd, seconds: 5)
                guard recv(fd, &reply, 4, 0) == 4 else { throw IPerf3Error.timedOut }
            } else {
                let fd = try Self.connectTCP(host: params.host, port: params.port, bufferBytes: buffer, boundInterface: params.boundInterface)
                dataFDs.append(fd)
                try writeAll(fd, cookie)
            }
        }

        // TEST_START (1), TEST_RUNNING (2).
        state = try readState(control, wait: 15)
        if state == 1 { state = try readState(control, wait: 15) }
        guard state == 2 else { throw IPerf3Error.protocolError(String(localized: "state \(Int(state)) instead of TEST_RUNNING")) }

        let counters = dataFDs.map { _ in ByteCounter() }
        let stop = LineCancelToken()
        let udpStats = UDPStatsBox(count: dataFDs.count)
        let cpu0 = Self.cpuSeconds()
        let t0 = Self.now()
        let group = DispatchGroup()
        let perStreamBps = params.udp ? params.udpBitsPerSecond / Double(params.streams) : 0
        let len = params.blockLength

        for (i, fd) in dataFDs.enumerated() {
            Self.setTimeouts(fd, seconds: 0.5)
            group.enter()
            let reverse = params.reverse, udp = params.udp, counter = counters[i]
            let userCancel = cancel
            Thread.detachNewThread {
                defer { group.leave() }
                let shouldStop = { stop.isCancelled || userCancel.isCancelled }
                switch (udp, reverse) {
                case (false, false): Self.tcpSend(fd, len: len, counter: counter, shouldStop: shouldStop)
                case (false, true): Self.tcpReceive(fd, counter: counter, shouldStop: shouldStop)
                case (true, false): Self.udpSend(fd, len: len, bps: perStreamBps, counter: counter, shouldStop: shouldStop)
                case (true, true): Self.udpReceive(fd, index: i, box: udpStats, counter: counter, shouldStop: shouldStop)
                }
            }
        }

        // Sample once a second.
        var intervals: [Double] = []
        var lastBytes: Int64 = 0
        for sec in 1...max(1, params.seconds) {
            let target = t0 + Double(sec)
            while Self.now() < target {
                if cancel.isCancelled { break }
                usleep(20_000)
            }
            if cancel.isCancelled { break }
            let total = counters.reduce(Int64(0)) { $0 + $1.value }
            let mbps = Double(total - lastBytes) * 8 / 1e6
            lastBytes = total
            intervals.append(mbps)
            progress?(sec, mbps)
        }
        let wall = Self.now() - t0
        if params.udp && !params.reverse { usleep(300_000) }   // let the receiver drain
        stop.cancel()
        group.wait()
        let cpu = Self.cpuSeconds() - cpu0
        try checkCancel()

        var result = IPerf3Result()
        result.streams = dataFDs.count
        result.bytes = counters.reduce(Int64(0)) { $0 + $1.value }
        result.seconds = max(wall, 0.001)
        result.intervals = intervals
        result.clientCPUCores = cpu / result.seconds
        result.receiveBufferBytes = rcvBuf
        if !params.udp && !params.reverse {
            let counts = dataFDs.compactMap { Self.tcpRetransmits($0) }
            result.retransmits = counts.isEmpty ? nil : counts.reduce(0, +)
        }

        // TEST_END → exchange results.
        try writeAll(control, [UInt8(bitPattern: 4)])
        Self.setTimeouts(control, seconds: 1)
        state = try readState(control, wait: 30)
        guard state == 13 else { throw IPerf3Error.protocolError(String(localized: "state \(Int(state)) instead of EXCHANGE_RESULTS")) }

        let myStreams: [[String: Any]] = (0..<dataFDs.count).map { i in
            let s = udpStats.snapshot(i)
            return ["id": i == 0 ? 1 : i + 2, "bytes": counters[i].value,
                    "retransmits": -1, "jitter": s.jitter, "errors": s.lost, "omitted_errors": 0,
                    "packets": s.received + s.lost, "omitted_packets": 0, "start_time": 0, "end_time": wall]
        }
        try sendJSON(control, [
            "cpu_util_total": result.clientCPUCores.map { $0 * 100 / Double(Foundation.ProcessInfo.processInfo.activeProcessorCount) } ?? 0,
            "cpu_util_user": 0, "cpu_util_system": 0,
            "sender_has_retransmits": result.retransmits == nil ? -1 : 1,
            "streams": myStreams,
        ])
        let server = try readJSON(control)
        result.serverCPUPercent = (server["cpu_util_total"] as? Double)
        let theirs = (server["streams"] as? [[String: Any]]) ?? []

        if params.reverse {
            // Server sent: its sender-side retransmits are the line-quality signal.
            if !params.udp {
                let rs = theirs.compactMap { ($0["retransmits"] as? Int) }.filter { $0 >= 0 }
                result.retransmits = rs.isEmpty ? nil : rs.reduce(0, +)
            }
        }
        if params.udp {
            if params.reverse {
                var packets = 0, lost = 0, ooo = 0
                var jitter = 0.0
                for i in 0..<dataFDs.count {
                    let s = udpStats.snapshot(i)
                    packets += s.received; lost += s.lost; ooo += s.outOfOrder; jitter += s.jitter
                }
                result.udpPackets = packets; result.udpLost = lost; result.udpOutOfOrder = ooo
                result.udpJitterMs = dataFDs.isEmpty ? 0 : jitter / Double(dataFDs.count) * 1000
            } else {
                // Server is the receiver: its numbers are authoritative.
                var packets = 0, lost = 0
                var jitter = 0.0
                for s in theirs {
                    let total = (s["packets"] as? Int) ?? 0
                    let errs = (s["errors"] as? Int) ?? 0
                    packets += max(0, total - errs); lost += errs
                    jitter += (s["jitter"] as? Double) ?? 0
                }
                result.udpPackets = packets; result.udpLost = lost
                result.udpJitterMs = theirs.isEmpty ? 0 : jitter / Double(theirs.count) * 1000
            }
        }

        // DISPLAY_RESULTS → done.
        _ = try? readState(control, wait: 10)
        try? writeAll(control, [UInt8(bitPattern: 16)])
        return result
    }

    // MARK: workers

    private static func tcpSend(_ fd: Int32, len: Int, counter: ByteCounter, shouldStop: () -> Bool) {
        let buf = [UInt8](repeating: 0x5a, count: len)
        buf.withUnsafeBytes { raw in
            while !shouldStop() {
                let r = send(fd, raw.baseAddress!, len, 0)
                if r > 0 { counter.add(r) }
                else if r < 0 && (errno == EAGAIN || errno == EINTR) { continue }
                else { return }
            }
        }
    }

    private static func tcpReceive(_ fd: Int32, counter: ByteCounter, shouldStop: () -> Bool) {
        let size = 1 << 20
        let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buf.deallocate() }
        while !shouldStop() {
            let r = recv(fd, buf, size, 0)
            if r > 0 { counter.add(r) }
            else if r < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            else { return }
        }
    }

    private static func udpSend(_ fd: Int32, len: Int, bps: Double, counter: ByteCounter, shouldStop: () -> Bool) {
        var packet = [UInt8](repeating: 0, count: len)
        let bytesPerSec = bps / 8
        let start = now()
        var count: UInt32 = 0
        var sentBytes = 0.0
        while !shouldStop() {
            let elapsed = now() - start
            var due = elapsed * bytesPerSec
            // A late wake-up must not turn into one big catch-up burst: a receiver with a default
            // ~200 KB socket buffer (stock Linux iperf3 -s) would drop it and the test would
            // report "loss" that no cable caused. Forgive lag beyond 1 ms of traffic.
            let maxLag = bytesPerSec * 0.001
            if due - sentBytes > maxLag { sentBytes = due - maxLag; due = elapsed * bytesPerSec }
            if sentBytes > due + Double(len) {   // ahead of schedule: nap a fraction of a millisecond
                usleep(200)
                continue
            }
            // Burst what's due (capped so we re-check the stop flag often).
            var burst = 0
            while sentBytes <= due && burst < 8 {
                let t = Date().timeIntervalSince1970
                let sec = UInt32(t), usec = UInt32((t - Double(sec)) * 1e6)
                count &+= 1
                packet.withUnsafeMutableBytes { p in
                    p.storeBytes(of: sec.bigEndian, toByteOffset: 0, as: UInt32.self)
                    p.storeBytes(of: usec.bigEndian, toByteOffset: 4, as: UInt32.self)
                    p.storeBytes(of: count.bigEndian, toByteOffset: 8, as: UInt32.self)
                }
                let r = send(fd, packet, len, 0)
                if r > 0 { counter.add(r); sentBytes += Double(len) }
                else {
                    // A send the kernel refused never reached the wire: don't let it show up as loss.
                    count &-= 1
                    if errno != ENOBUFS && errno != EAGAIN { return }
                    usleep(100)
                }
                burst += 1
            }
        }
    }

    private static func udpReceive(_ fd: Int32, index: Int, box: UDPStatsBox, counter: ByteCounter, shouldStop: () -> Bool) {
        let size = 2048
        let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buf.deallocate() }
        var stats = UDPReceiveStats()
        while !shouldStop() {
            let r = recv(fd, buf, size, 0)
            if r >= 12 {
                counter.add(r)
                let sec = UInt32(bigEndian: buf.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
                let usec = UInt32(bigEndian: buf.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
                let c = UInt32(bigEndian: buf.loadUnaligned(fromByteOffset: 8, as: UInt32.self))
                stats.record(count: Int64(c) - 1, sentSec: sec, sentUsec: usec, nowSec: Date().timeIntervalSince1970)
            } else if r < 0 && errno != EAGAIN && errno != EINTR { break }
        }
        box.store(index, stats)
    }

    private static func connectUDP(host: String, port: Int, buffer: Int, boundInterface: UInt32 = 0) throws -> Int32 {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_DGRAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &res)
        guard rc == 0, let ai = res else { throw IPerf3Error.connectFailed(String(cString: gai_strerror(rc))) }
        defer { freeaddrinfo(res) }
        let fd = socket(ai.pointee.ai_family, SOCK_DGRAM, 0)
        guard fd >= 0 else { throw IPerf3Error.connectFailed(String(cString: strerror(errno))) }
        bind(fd, family: ai.pointee.ai_family, toInterface: boundInterface)
        var b = Int32(buffer)
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &b, 4)
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &b, 4)
        guard connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 else {
            let e = errno; close(fd)
            throw IPerf3Error.connectFailed(String(cString: strerror(e)))
        }
        return fd
    }

    private static func granted(_ fd: Int32, _ opt: Int32) -> Int? {
        var v: Int32 = 0; var l = socklen_t(4)
        return getsockopt(fd, SOL_SOCKET, opt, &v, &l) == 0 ? Int(v) : nil
    }
}

/// Per-stream UDP receive stats, written once by each worker when it finishes.
private final class UDPStatsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [UDPReceiveStats]
    init(count: Int) { all = Array(repeating: UDPReceiveStats(), count: count) }
    func store(_ i: Int, _ s: UDPReceiveStats) { lock.lock(); all[i] = s; lock.unlock() }
    func snapshot(_ i: Int) -> UDPReceiveStats { lock.lock(); defer { lock.unlock() }; return all[i] }
}
