import Foundation

// What a shared Line Test result says — and, just as deliberately, what it never says.
//
// The card model is built from the measurements and verdict and carries only figures: no server
// address, hostname, IP, MAC or interface name ever reaches it, so nothing identifying can leak
// into a picture or a pasted report. The one free-text field is the label the user types
// ("Office run"), and it is empty unless they set it.

struct LineShareCard: Equatable, Sendable {
    var overall: LineVerdict.Overall
    var verdictTitle: String
    var targetLabel: String
    var downMbps: Double?
    var upMbps: Double?
    var linkSpeedMbps: Int?
    var fullDuplex: Bool?
    var wiredAdapter: Bool
    var latencyAvgMs: Double?
    var jitterMs: Double?
    /// Worst of ping loss and UDP loss across both directions, percent.
    var lossPercent: Double?
    var downCurve: [Double]
    var upCurve: [Double]
    var date: Date
    /// The user's own caption; nil when empty.
    var label: String?
    /// Reasons that aren't a clean pass, with any interface name replaced.
    var reasons: [String]

    static let maxLabelLength = 40
    static let maxCurvePoints = 60

    init(measurements m: LineMeasurements, verdict v: LineVerdict, label: String? = nil, date: Date = Date()) {
        overall = v.overall
        verdictTitle = v.title
        targetLabel = m.target.label
        downMbps = m.download?.mbps
        upMbps = m.upload?.mbps
        linkSpeedMbps = m.link?.speedMbps
        fullDuplex = m.link?.fullDuplex
        wiredAdapter = m.boundToWired
        latencyAvgMs = m.latency?.avgMs
        jitterMs = m.latency?.jitterMs
        let losses = [m.latency?.lossPercent, m.udpDownload?.lossPercent, m.udpUpload?.lossPercent].compactMap { $0 }
        lossPercent = losses.max()
        downCurve = Self.thin(m.download?.intervals ?? [])
        upCurve = Self.thin(m.upload?.intervals ?? [])
        self.date = date
        let trimmed = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maxLabelLength))
        let iface = m.link?.interface
        reasons = v.findings.filter { $0.severity != .pass }.map { f in
            guard let iface, !iface.isEmpty else { return f.message }
            return f.message.replacingOccurrences(of: iface, with: String(localized: "The link"))
        }
    }

    /// Evenly thinned so a 5-minute run still draws a clean line.
    static func thin(_ v: [Double]) -> [Double] {
        guard v.count > maxCurvePoints else { return v }
        return (0..<maxCurvePoints).map { v[$0 * (v.count - 1) / (maxCurvePoints - 1)] }
    }

    var linkText: String? {
        guard let s = linkSpeedMbps else { return nil }
        let speed = LineQualityVerdict.mbpsText(Double(s))
        switch fullDuplex {
        case true?: return String(localized: "\(speed) · full duplex")
        case false?: return String(localized: "\(speed) · half duplex")
        default: return speed
        }
    }

    /// The plain-text report that rides beside the picture.
    var text: String {
        var out: [String] = []
        out.append(String(localized: "Blip cable speed test") + (label.map { " — \($0)" } ?? ""))
        out.append("\(verdictTitle) (\(String(localized: "target")) \(targetLabel))")
        out.append("")
        if let d = downMbps { out.append("\(String(localized: "Download")): \(LineQualityVerdict.mbpsText(d))") }
        if let u = upMbps { out.append("\(String(localized: "Upload")): \(LineQualityVerdict.mbpsText(u))") }
        if let l = linkText { out.append("\(String(localized: "Link")): \(l)") }
        if let a = latencyAvgMs { out.append("\(String(localized: "Latency")): " + String(format: "%.2f ms", a) + (jitterMs.map { " · \(String(localized: "Jitter")) " + String(format: "%.2f ms", $0) } ?? "")) }
        if let p = lossPercent { out.append("\(String(localized: "Loss")): " + String(format: "%.2f%%", p)) }
        if !reasons.isEmpty { out.append(""); out.append(contentsOf: reasons.map { "• \($0)" }) }
        out.append("")
        out.append("\(String(localized: "Measured with Blip")) · wemiller.com/apps/blip")
        return out.joined(separator: "\n")
    }
}
