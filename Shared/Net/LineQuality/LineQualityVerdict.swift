import Foundation

// Line Quality — qualify an Ethernet run at 1 / 2.5 / 5 / 10 Gbit/s.
//
// This file is the pure part: the measurement model and the verdict. It mirrors
// desktop/crates/core/src/linetest/verdict.rs rule for rule (same thresholds, same finding codes),
// so the Mac, iPhone, Windows and Linux builds agree on every result.
//
// The verdict keeps two questions apart that raw speed tests blur together:
//   • Is the LINE bad?  (negotiated speed, duplex, retransmits, UDP loss, jitter, stalls) → cable/link
//   • Is the HOST slow? (throughput short while the line is clean — CPU, buffers, offload) → host
// A run that is clean but slow is "host-limited", never "bad cable".

enum LineTarget: String, CaseIterable, Codable, Identifiable, Sendable {
    case g1 = "1G", g2_5 = "2.5G", g5 = "5G", g10 = "10G"
    var id: String { rawValue }
    var mbps: Double {
        switch self { case .g1: return 1000; case .g2_5: return 2500; case .g5: return 5000; case .g10: return 10_000 }
    }
    /// TCP payload efficiency at MTU 1500: 1448 bytes of payload per 1538 on the wire.
    var goodputCeiling: Double { mbps * 0.94 }
    /// What a healthy run must reach: 90% of the ceiling (10G → 8460 Mbit/s).
    var throughputPass: Double { goodputCeiling * 0.90 }
    /// UDP is offered at 40% of the target, capped at 500 Mbit/s: enough frames to expose a marginal
    /// cable (a bad pair corrupts frames at any rate, and TCP shows the same corruption at full
    /// speed), light enough for a stock single-threaded `iperf3 -s` to keep up (≈43k packets/s; a NAS-class server lost 18% of a 1 Gbit/s stream).
    var udpOfferedMbps: Double { min(mbps * 0.4, 500) }
    var label: String { rawValue }
}

struct LineLinkInfo: Equatable, Sendable {
    enum Medium: String, Sendable { case ethernet, wifi, other, unknown }
    var interface: String
    var medium: Medium
    /// Negotiated speed in Mbit/s; nil = the OS doesn't report one (Wi-Fi, virtual NICs).
    var speedMbps: Int?
    /// nil = unknown.
    var fullDuplex: Bool?
}

struct LineLatencyStats: Equatable, Sendable {
    var sent: Int
    var lost: Int
    var minMs: Double, avgMs: Double, p50Ms: Double, p95Ms: Double, p99Ms: Double, maxMs: Double
    /// Mean absolute difference of consecutive round trips.
    var jitterMs: Double
    var lossPercent: Double { sent > 0 ? Double(lost) / Double(sent) * 100 : 0 }

    static func compute(samplesMs: [Double], sent: Int) -> LineLatencyStats? {
        guard !samplesMs.isEmpty else { return nil }
        let sorted = samplesMs.sorted()
        func pct(_ p: Double) -> Double {
            let idx = Int((Double(sorted.count - 1) * p).rounded(.up))
            return sorted[min(max(idx, 0), sorted.count - 1)]
        }
        var jitter = 0.0
        if samplesMs.count > 1 {
            for i in 1..<samplesMs.count { jitter += abs(samplesMs[i] - samplesMs[i - 1]) }
            jitter /= Double(samplesMs.count - 1)
        }
        return LineLatencyStats(sent: sent, lost: max(0, sent - samplesMs.count),
                                minMs: sorted[0], avgMs: samplesMs.reduce(0, +) / Double(samplesMs.count),
                                p50Ms: pct(0.5), p95Ms: pct(0.95), p99Ms: pct(0.99), maxMs: sorted[sorted.count - 1],
                                jitterMs: jitter)
    }
}

struct LineTCPResult: Equatable, Sendable {
    var mbps: Double
    var bytes: Int64
    var streams: Int
    /// Retransmitted segments summed over streams; nil = the stack didn't report (NOT zero).
    var retransmits: Int?
    /// Total Mbit/s for each elapsed second.
    var intervals: [Double]
    /// The server's own CPU use (iperf3 `cpu_util_total`), percent.
    var serverCPUPercent: Double?
    /// Client CPU seconds used per wall second (1.0 = one core fully busy).
    var clientCPUCores: Double?

    var retransmitRate: Double? {
        guard let r = retransmits, bytes > 0 else { return nil }
        return Double(r) / (Double(bytes) / 1448.0)
    }
}

struct LineUDPResult: Equatable, Sendable {
    var offeredMbps: Double
    var achievedMbps: Double
    var packets: Int
    var lost: Int
    var jitterMs: Double
    var outOfOrder: Int?
    /// Receive buffer the OS actually granted, bytes.
    var receiveBufferBytes: Int?
    var lossPercent: Double { packets + lost > 0 ? Double(lost) / Double(packets + lost) * 100 : 0 }
}

struct LineMeasurements: Equatable, Sendable {
    var target: LineTarget
    var link: LineLinkInfo?
    var latency: LineLatencyStats?
    var download: LineTCPResult?
    var upload: LineTCPResult?
    var udpDownload: LineUDPResult?
    var udpUpload: LineUDPResult?
    /// Phases that couldn't run (for example UDP blocked by a firewall); shown as info, never a pass.
    var notes: [String] = []
    /// The most this device's own USB port can carry (Mbit/s), when the test ran through a USB
    /// Ethernet adapter on a device whose port is slower than the target (a non-Pro iPhone's
    /// USB 2.0 is 480). nil = no known host limit. A host limit never blames the cable.
    var hostUSBLimitMbps: Int?
    /// True when the sockets were bound to the wired interface (iOS with a USB-C Ethernet adapter).
    var boundToWired = false
}

struct LineFinding: Identifiable, Equatable, Sendable {
    enum Category: String, Sendable { case link, cable, host, server, info }
    enum Severity: Int, Comparable, Sendable {
        case pass = 0, warn = 1, fail = 2
        static func < (l: Severity, r: Severity) -> Bool { l.rawValue < r.rawValue }
    }
    var category: Category
    var severity: Severity
    var code: String
    var message: String
    var id: String { code }
    /// Link and cable findings describe the physical run; host findings never fail it.
    var isLine: Bool { category == .link || category == .cable }
}

struct LineVerdict: Equatable, Sendable {
    enum Overall: String, Sendable { case pass, marginal, hostLimited, fail }
    var overall: Overall
    var title: String
    var findings: [LineFinding]
}

enum LineQualityVerdict {
    static func mbpsText(_ mbps: Double) -> String {
        mbps >= 1000 ? String(format: "%.2f Gbit/s", mbps / 1000) : String(format: "%.0f Mbit/s", mbps)
    }

    static func evaluate(_ m: LineMeasurements) -> LineVerdict {
        var f: [LineFinding] = []
        func add(_ c: LineFinding.Category, _ s: LineFinding.Severity, _ code: String, _ msg: String) {
            f.append(LineFinding(category: c, severity: s, code: code, message: msg))
        }
        func sev(_ code: String) -> LineFinding.Severity { f.first { $0.code == code }?.severity ?? .pass }
        let target = m.target

        for (i, n) in m.notes.enumerated() { add(.info, .pass, "note.\(i)", n) }

        // ── link ──
        var linkBelowTarget: Int?
        // A device whose own USB port is slower than the target can't tell a slow cable from a slow port.
        let usbLimit: Int? = m.hostUSBLimitMbps.flatMap { Double($0) < target.mbps ? $0 : nil }
        if let cap = usbLimit {
            add(.info, .pass, "host.usb", String(localized: "This device's USB port tops out at \(mbpsText(Double(cap))), so it can't carry \(target.label) however good the cable is."))
        }
        if let link = m.link {
            if link.medium == .wifi {
                add(.link, .warn, "link.medium", String(localized: "The test ran over Wi-Fi (\(link.interface)), so it says nothing about a cable run. Plug in by Ethernet."))
            } else if let speed = link.speedMbps {
                if Double(speed) + 0.5 < target.mbps, let cap = usbLimit {
                    add(.host, .fail, "link.speed", String(localized: "\(link.interface) negotiated \(mbpsText(Double(speed))), below the \(target.label) target, but this device's USB port is limited to \(mbpsText(Double(cap))), so the cable can't be judged from here. Test from a computer or a device with a faster port."))
                } else if Double(speed) + 0.5 < target.mbps {
                    linkBelowTarget = speed
                    add(.link, .fail, "link.speed", String(localized: "\(link.interface) negotiated \(mbpsText(Double(speed))), below the \(target.label) target. A marginal cable or port makes both ends fall back to a slower speed."))
                } else {
                    add(.link, .pass, "link.speed", String(localized: "\(link.interface) negotiated \(mbpsText(Double(speed)))."))
                }
            } else {
                add(.info, .pass, "link.speed", String(localized: "\(link.interface) doesn't report a negotiated speed."))
            }
            if let full = link.fullDuplex {
                if full { add(.link, .pass, "link.duplex", String(localized: "Full duplex.")) }
                else { add(.link, .fail, "link.duplex", String(localized: "The link negotiated half duplex, usually a bad cable or a forced setting.")) }
            }
        }

        // ── TCP retransmits, stability, throughput, per direction ──
        let dirs: [(String, String, LineTCPResult?)] = [
            ("down", String(localized: "Download"), m.download),
            ("up", String(localized: "Upload"), m.upload),
        ]
        for (key, name, r) in dirs {
            guard let r else { continue }
            let rc = "tcp.retransmits.\(key)"
            if let rate = r.retransmitRate, let n = r.retransmits {
                let pct = rate * 100
                if rate > 0.01 {
                    add(.cable, .fail, rc, String(localized: "\(name): \(n) retransmitted segments (\(String(format: "%.2f", pct))%). Frames are being corrupted or dropped on the wire."))
                } else if rate > 0.001 {
                    add(.cable, .warn, rc, String(localized: "\(name): \(n) retransmitted segments (\(String(format: "%.2f", pct))%), slightly high."))
                } else {
                    add(.cable, .pass, rc, String(localized: "\(name): \(n) retransmits."))
                }
            } else {
                add(.info, .pass, rc, String(localized: "\(name): retransmits weren't reported by this network stack."))
            }

            // Stability: per-second throughput after the 2 s ramp.
            let steady = Array(r.intervals.dropFirst(2))
            if steady.count >= 3 {
                let med = steady.sorted()[steady.count / 2]
                if med > 0 {
                    let low = steady.filter { $0 < med * 0.5 }.count
                    let crater = steady.contains { $0 < med * 0.1 }
                    let sc = "stability.\(key)"
                    if low >= 3 || crater {
                        add(.cable, .fail, sc, String(localized: "\(name) throughput collapsed in \(low) of \(steady.count) seconds. The link is flapping or renegotiating."))
                    } else if low >= 2 {
                        add(.cable, .warn, sc, String(localized: "\(name) throughput dipped below half in \(low) of \(steady.count) seconds."))
                    } else {
                        add(.cable, .pass, sc, String(localized: "\(name) throughput held steady for \(steady.count) seconds."))
                    }
                }
            }
        }

        // ── latency ──
        if let l = m.latency {
            if l.lost > 0 {
                // One stray ping of a hundred is noise on a loaded host, not a cable fault.
                let s: LineFinding.Severity = l.lossPercent > 2 ? .fail : (l.lossPercent > 1 ? .warn : .pass)
                add(.cable, s, "latency.loss", String(localized: "\(l.lost) of \(l.sent) pings were lost."))
            } else {
                add(.cable, .pass, "latency.loss", String(localized: "No ping loss (\(l.sent) pings)."))
            }
            if l.p99Ms > 20 {
                add(.cable, .warn, "latency.p99", String(format: String(localized: "Latency is high for a wired LAN: 99th percentile %.1f ms."), l.p99Ms))
            }
        }
        let latencyBad = (m.latency?.lossPercent ?? 0) > 1

        // ── UDP ──
        let udps: [(String, String, LineUDPResult?)] = [
            ("down", String(localized: "Download"), m.udpDownload),
            ("up", String(localized: "Upload"), m.udpUpload),
        ]
        let stabilityBad = sev("stability.down") != .pass || sev("stability.up") != .pass
        for (key, name, u) in udps {
            guard let u else { continue }
            let lossPct = u.lossPercent
            let lc = "udp.loss.\(key)"
            let otherBad = sev("tcp.retransmits.\(key)") != .pass || stabilityBad || latencyBad || sev("link.speed") == .fail
            if lossPct > 0.1 {
                if !otherBad {
                    var msg = String(format: String(localized: "%@: %.2f%% UDP loss at %@ offered, but TCP retransmits, ping, stability and the link are clean. A cable fault drops TCP frames too, so this looks like a receive-buffer or CPU limit on one host, not the cable."), name, lossPct, mbpsText(u.offeredMbps))
                    if let b = u.receiveBufferBytes { msg += " " + String(localized: "(receive buffer granted: \(b / 1024) KiB)") }
                    add(.host, .pass, lc, msg)   // a note: the line is proven clean by TCP, ping and link
                } else {
                    add(.cable, .fail, lc, String(format: String(localized: "%@: %.2f%% UDP loss at %@ offered."), name, lossPct, mbpsText(u.offeredMbps)))
                }
            } else if lossPct > 0.01 {
                // Well under 0.1% with clean TCP and link is host receive-buffer noise: a note, never a downgrade.
                add(.cable, .pass, lc, String(format: String(localized: "%@: %.3f%% UDP loss, within normal noise."), name, lossPct))
            } else {
                add(.cable, .pass, lc, String(format: String(localized: "%@: no UDP loss at %@ offered."), name, mbpsText(u.offeredMbps)))
            }
            let jc = "udp.jitter.\(key)"
            if u.jitterMs > 5 {
                add(.cable, .warn, jc, String(format: String(localized: "%@: UDP jitter %.2f ms, high for a LAN."), name, u.jitterMs))
            } else {
                add(.cable, .pass, jc, String(format: String(localized: "%@: UDP jitter %.3f ms."), name, u.jitterMs))
            }
        }

        // ── throughput: a HOST finding, never a cable failure ──
        let lineClean = !f.contains { $0.isLine && $0.severity == .fail }
        let need = target.throughputPass
        for (key, name, r) in dirs {
            guard let r else { continue }
            let code = "throughput.\(key)"
            if r.mbps >= need {
                add(.host, .pass, code, String(localized: "\(name): \(mbpsText(r.mbps)) (needs \(mbpsText(need)))."))
                continue
            }
            var msg: String
            if let cap = usbLimit {
                msg = String(localized: "\(name): \(mbpsText(r.mbps)), short of \(mbpsText(need)). This device's USB port is limited to \(mbpsText(Double(cap))), so the shortfall is the device, not the cable.")
            } else if let slow = linkBelowTarget {
                msg = String(localized: "\(name): \(mbpsText(r.mbps)), short of \(mbpsText(need)) because the link only negotiated \(mbpsText(Double(slow))).")
            } else if lineClean {
                msg = String(localized: "\(name): \(mbpsText(r.mbps)), short of \(mbpsText(need)). The line is clean, so this is the host or server (CPU, buffers, offload), not the cable.")
            } else {
                msg = String(localized: "\(name): \(mbpsText(r.mbps)), short of \(mbpsText(need)).")
            }
            var hints: [String] = []
            if let s = r.serverCPUPercent, s > 85 { hints.append(String(format: String(localized: "the server's CPU was %.0f%% busy"), s)) }
            if let c = r.clientCPUCores, c >= 0.85 * Double(max(r.streams, 1)) {
                hints.append(String(format: String(localized: "this device's CPU was saturated (%.1f cores busy)"), c))
            }
            if !hints.isEmpty { msg += " " + String(localized: "Likely cause: ") + hints.joined(separator: ", ") + "." }
            add(.host, .fail, code, msg)
        }

        f.sort { $0.severity > $1.severity }
        let overall: LineVerdict.Overall
        let title: String
        if f.contains(where: { $0.isLine && $0.severity == .fail }) {
            overall = .fail; title = String(localized: "Not qualified for \(target.label)")
        } else if f.contains(where: { $0.category == .host && $0.severity == .fail }) {
            overall = .hostLimited
            title = usbLimit != nil ? String(localized: "Limited by this device's USB port") : String(localized: "Line clean, host-limited")
        } else if f.contains(where: { $0.severity == .warn }) {
            overall = .marginal; title = String(localized: "Marginal")
        } else {
            overall = .pass; title = String(localized: "Qualified for \(target.label)")
        }
        return LineVerdict(overall: overall, title: title, findings: f)
    }
}
