import Foundation

/// The server half of the iperf3 protocol, enough to exercise Blip's client on loopback.
/// One test at a time (like the real thing); runs on its own threads.
final class MockIPerf3Server: @unchecked Sendable {
    let port: Int
    private var listener: Int32
    private let refuseAfterTest: Double
    private let udp: Int32
    private let firstState: Int8
    private let serverRetransmits: Int
    private let udpReportLostPerStream: Int
    private let udpDropEvery: Int
    private let failUDP: Bool
    private let lock = NSLock()
    private var _lastParams: [String: Any]?
    private var _udpReceived = 0
    private var stopped = false

    var lastParams: [String: Any]? { lock.lock(); defer { lock.unlock() }; return _lastParams }
    var udpDatagramsReceived: Int { lock.lock(); defer { lock.unlock() }; return _udpReceived }

    init(firstState: Int8 = 9, serverRetransmits: Int = -1, udpReportLostPerStream: Int = 0,
         udpDropEvery: Int = 0, failUDP: Bool = false, refuseAfterTest: Double = 0) throws {
        self.refuseAfterTest = refuseAfterTest
        self.firstState = firstState; self.serverRetransmits = serverRetransmits
        self.udpReportLostPerStream = udpReportLostPerStream; self.udpDropEvery = udpDropEvery
        self.failUDP = failUDP
        var one: Int32 = 1
        func bindLoopback(_ type: Int32, port: UInt16) throws -> (Int32, UInt16) {
            let fd = socket(AF_INET, type, 0)
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
            var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET)
            a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_port = port.bigEndian
            let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
            guard ok == 0 else { throw NSError(domain: "mock", code: Int(errno)) }
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(fd, $0, &len) } }
            return (fd, UInt16(bigEndian: a.sin_port))
        }
        var lfd: Int32 = -1, ufd: Int32 = -1, p: UInt16 = 0
        for _ in 0..<20 {   // find a port free for both TCP and UDP
            let (l, lp) = try bindLoopback(SOCK_STREAM, port: 0)
            if let (u, _) = try? bindLoopback(SOCK_DGRAM, port: lp) { lfd = l; ufd = u; p = lp; break }
            close(l)
        }
        guard lfd >= 0 else { throw NSError(domain: "mock", code: 1) }
        listen(lfd, 16)
        listener = lfd; udp = ufd; port = Int(p)
        Thread.detachNewThread { [self] in acceptLoop() }
    }

    func stop() {
        lock.lock(); stopped = true; lock.unlock()
        close(listener); close(udp)
    }
    private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

    // MARK: helpers
    private func readN(_ fd: Int32, _ n: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: n); var got = 0
        while got < n {
            let r = out.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, n - got, 0) }
            if r > 0 { got += r } else if r < 0 && (errno == EINTR || errno == EAGAIN) { continue } else { return nil }
        }
        return out
    }
    private func noSigPipe(_ fd: Int32) { var one: Int32 = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4) }
    private func writeN(_ fd: Int32, _ b: [UInt8]) { _ = b.withUnsafeBytes { send(fd, $0.baseAddress!, b.count, 0) } }
    private func readJSON(_ fd: Int32) -> [String: Any]? {
        guard let h = readN(fd, 4) else { return nil }
        let n = Int(UInt32(bigEndian: h.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
        guard let body = readN(fd, n) else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any]
    }
    private func writeJSON(_ fd: Int32, _ o: [String: Any]) {
        let d = [UInt8]((try? JSONSerialization.data(withJSONObject: o)) ?? Data())
        var m = [UInt8](repeating: 0, count: 4)
        withUnsafeBytes(of: UInt32(d.count).bigEndian) { m.replaceSubrange(0..<4, with: $0) }
        writeN(fd, m + d)
    }

    /// Real iperf3 closes its listener while a test runs and for a moment after: refuse connections
    /// for `refuseAfterTest` seconds, then listen again on the same port.
    private func reopenListenerAfterPause() {
        close(listener)
        usleep(UInt32(refuseAfterTest * 1_000_000))
        var one: Int32 = 1
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
        var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_port = UInt16(port).bigEndian
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        listen(fd, 16)
        listener = fd
    }

    // MARK: protocol
    private func acceptLoop() {
        while !isStopped {
            let c = accept(listener, nil, nil)
            if c < 0 { return }
            noSigPipe(c)
            handle(c)
            close(c)
            if refuseAfterTest > 0 { reopenListenerAfterPause() }
        }
    }

    private func handle(_ control: Int32) {
        guard readN(control, 37) != nil else { return }
        writeN(control, [UInt8(bitPattern: firstState)])
        guard firstState == 9 else { return }
        guard let params = readJSON(control) else { return }
        lock.lock(); _lastParams = params; lock.unlock()
        let isUDP = params["udp"] as? Bool == true
        let reverse = params["reverse"] as? Bool == true
        let n = (params["parallel"] as? Int) ?? 1
        let len = (params["len"] as? Int) ?? 131072
        if isUDP && failUDP { return }   // drop the control connection: client sees a protocol failure
        writeN(control, [10])

        var dataTCP: [Int32] = []
        var udpPeers: [(sockaddr_in, socklen_t)] = []
        for _ in 0..<n {
            if isUDP {
                var buf = [UInt8](repeating: 0, count: 16)
                var from = sockaddr_in(); var fl = socklen_t(MemoryLayout<sockaddr_in>.size)
                let r = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(udp, &buf, 16, 0, $0, &fl) } }
                guard r > 0 else { return }
                var reply: [UInt8] = [0x36, 0x37, 0x38, 0x39]
                _ = withUnsafePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(udp, &reply, 4, 0, $0, fl) } }
                udpPeers.append((from, fl))
            } else {
                let d = accept(listener, nil, nil)
                guard d >= 0 else { return }
                noSigPipe(d)
                guard readN(d, 37) != nil else { return }
                dataTCP.append(d)
            }
        }
        writeN(control, [1]); writeN(control, [2])
        let streamsTCP = dataTCP, peers = udpPeers

        let stop = Flag()
        let group = DispatchGroup()
        let counts = Counts(n)
        for i in 0..<n {
            group.enter()
            Thread.detachNewThread { [self] in
                defer { group.leave() }
                if isUDP {
                    if reverse { udpSendLoop(peer: peers[i], len: len, stop: stop) }
                    else { if i == 0 { udpRecvLoop(stop: stop, counts: counts, n: n) } }
                } else {
                    var tv = timeval(tv_sec: 0, tv_usec: 200_000)
                    setsockopt(streamsTCP[i], SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                    setsockopt(streamsTCP[i], SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                    let buf = [UInt8](repeating: 1, count: 65536)
                    while !stop.on {
                        if reverse {
                            let r = buf.withUnsafeBytes { send(streamsTCP[i], $0.baseAddress!, buf.count, 0) }
                            if r < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) { continue }
                            if r <= 0 { return }
                        } else {
                            var rb = [UInt8](repeating: 0, count: 65536)
                            let r = recv(streamsTCP[i], &rb, rb.count, 0)
                            if r == 0 { return }
                            if r < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR { return }
                        }
                    }
                }
            }
        }
        // Wait for TEST_END from the client.
        _ = readN(control, 1)
        stop.on = true
        group.wait()
        dataTCP.forEach { close($0) }
        writeN(control, [13])
        _ = readJSON(control)
        let received = counts.total
        var streams: [[String: Any]] = []
        for i in 0..<n {
            streams.append(["id": i == 0 ? 1 : i + 2, "bytes": 1000, "retransmits": serverRetransmits,
                            "jitter": 0.00025, "errors": udpReportLostPerStream, "omitted_errors": 0,
                            "packets": isUDP && !reverse ? received / n + udpReportLostPerStream : 0,
                            "omitted_packets": 0, "start_time": 0, "end_time": 1])
        }
        writeJSON(control, ["cpu_util_total": 12.5, "cpu_util_user": 5.0, "cpu_util_system": 7.5,
                            "sender_has_retransmits": serverRetransmits >= 0 ? 1 : -1, "streams": streams])
        writeN(control, [14])
        _ = readN(control, 1)
    }

    private func udpRecvLoop(stop: Flag, counts: Counts, n: Int) {
        var tv = timeval(tv_sec: 0, tv_usec: 100_000)
        setsockopt(udp, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var buf = [UInt8](repeating: 0, count: 2048)
        while !stop.on {
            let r = recv(udp, &buf, buf.count, 0)
            if r > 0 { counts.add(); lock.lock(); _udpReceived += 1; lock.unlock() }
        }
    }

    private func udpSendLoop(peer: (sockaddr_in, socklen_t), len: Int, stop: Flag) {
        var packet = [UInt8](repeating: 0, count: len)
        var count: UInt32 = 0
        var dest = peer.0
        while !stop.on {
            count += 1
            if udpDropEvery > 0 && Int(count) % udpDropEvery == 0 { continue }   // a gap the client must notice
            let t = Date().timeIntervalSince1970
            let sec = UInt32(t), usec = UInt32((t - Double(sec)) * 1e6)
            packet.withUnsafeMutableBytes { p in
                p.storeBytes(of: sec.bigEndian, toByteOffset: 0, as: UInt32.self)
                p.storeBytes(of: usec.bigEndian, toByteOffset: 4, as: UInt32.self)
                p.storeBytes(of: count.bigEndian, toByteOffset: 8, as: UInt32.self)
            }
            _ = withUnsafePointer(to: &dest) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(udp, packet, len, 0, $0, peer.1) } }
            usleep(400)
        }
    }

    private final class Flag: @unchecked Sendable {
        private let l = NSLock(); private var v = false
        var on: Bool { get { l.lock(); defer { l.unlock() }; return v } set { l.lock(); v = newValue; l.unlock() } }
    }
    private final class Counts: @unchecked Sendable {
        private let l = NSLock(); private var n = 0
        init(_ streams: Int) {}
        func add() { l.lock(); n += 1; l.unlock() }
        var total: Int { l.lock(); defer { l.unlock() }; return n }
    }
}
