import SwiftUI

// State behind the cable (local) speed test, shared by the Mac panel + window and the iPhone/iPad
// Speed tab. It owns the settings (so the server is remembered), the live run, and the result.

@MainActor
final class LineQualityModel: ObservableObject {
    static let recentLimit = 5

    private let defaults: UserDefaults

    // MARK: Settings (persisted)
    @Published var host: String { didSet { defaults.set(host, forKey: "lineTest.host") } }
    @Published var targetRaw: String { didSet { defaults.set(targetRaw, forKey: "lineTest.target") } }
    @Published var streams: Int { didSet { defaults.set(streams, forKey: "lineTest.streams") } }
    /// 0 = quick, otherwise sustained minutes.
    @Published var minutes: Int { didSet { defaults.set(minutes, forKey: "lineTest.minutes") } }
    /// Optional caption for the share card ("Office run"). Never a server address.
    @Published var label: String { didSet { defaults.set(label, forKey: "lineTest.label") } }
    @Published private(set) var recent: [String]

    // MARK: Run state
    @Published private(set) var running = false
    @Published private(set) var progress: LineProgress?
    @Published private(set) var downCurve: [Double] = []
    @Published private(set) var upCurve: [Double] = []
    @Published private(set) var liveMbps: Double = 0
    @Published private(set) var measurements: LineMeasurements?
    @Published private(set) var verdict: LineVerdict?
    @Published private(set) var finishedAt: Date?
    @Published var errorText: String?

    private var cancel = LineCancelToken()

    /// Entitlement seam. The Mac app wires this to Blip Pro (Cable Speed Test is a Pro feature);
    /// the default allows, so other hosts and tests are unaffected.
    var isAllowed: () -> Bool = { true }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        host = defaults.string(forKey: "lineTest.host") ?? ""
        targetRaw = defaults.string(forKey: "lineTest.target") ?? LineTarget.g10.rawValue
        let s = defaults.integer(forKey: "lineTest.streams")
        streams = s == 0 ? 4 : s
        minutes = defaults.integer(forKey: "lineTest.minutes")
        label = defaults.string(forKey: "lineTest.label") ?? ""
        recent = defaults.stringArray(forKey: "lineTest.recent") ?? []
    }

    var target: LineTarget { LineTarget(rawValue: targetRaw) ?? .g10 }

    /// "host" or "host:port" → (host, port).
    static func parse(_ raw: String) -> (host: String, port: Int) {
        var h = raw.trimmingCharacters(in: .whitespaces)
        var port = 5201
        if let i = h.lastIndex(of: ":"), !h.contains("]"), h.filter({ $0 == ":" }).count == 1,
           let p = Int(h[h.index(after: i)...]) {
            port = p; h = String(h[..<i])
        }
        return (h, port)
    }

    var config: LineTestConfig {
        let (h, port) = Self.parse(host)
        var c = LineTestConfig(host: h, port: port, target: target, streams: streams,
                               duration: minutes == 0 ? .quick : .custom(seconds: minutes * 60))
        #if os(iOS)
        c.preferWired = true
        c.hostUSBLimitMbps = DeviceUSBLimit.current
        #endif
        return c
    }

    var canStart: Bool { !running && !config.host.isEmpty }

    /// The shareable summary of the finished run (figures only; see `LineShareCard`).
    var card: LineShareCard? {
        guard let m = measurements, let v = verdict else { return nil }
        return LineShareCard(measurements: m, verdict: v, label: label, date: finishedAt ?? Date())
    }

    /// Back to the setup screen without losing the remembered server.
    func clearResult() { guard !running else { return }; measurements = nil; verdict = nil; errorText = nil }

    func useRecent(_ server: String) { host = server }

    func forgetRecent() { recent = []; defaults.removeObject(forKey: "lineTest.recent") }

    func remember(_ server: String) {
        let s = server.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        recent = Array(([s] + recent.filter { $0 != s }).prefix(Self.recentLimit))
        defaults.set(recent, forKey: "lineTest.recent")
    }

    func start() { start(config) }

    func start(_ config: LineTestConfig) {
        guard !running, isAllowed() else { return }
        running = true; errorText = nil; verdict = nil; measurements = nil
        downCurve = []; upCurve = []; liveMbps = 0; progress = nil; finishedAt = nil
        remember(host)
        let token = LineCancelToken()
        cancel = token
        let sink = Sink(self)
        Task.detached(priority: .userInitiated) {
            do {
                let m = try LineQualityRunner.run(config, cancel: token) { sink.progress($0) }
                sink.finished(m)
            } catch {
                sink.failed(error)
            }
        }
    }

    /// Hops results from the worker threads back to the main actor.
    private final class Sink: @unchecked Sendable {
        private weak var model: LineQualityModel?
        init(_ m: LineQualityModel) { model = m }
        func progress(_ p: LineProgress) { Task { @MainActor [model] in model?.update(p) } }
        func finished(_ m: LineMeasurements) { Task { @MainActor [model] in model?.finish(m) } }
        func failed(_ e: Error) { Task { @MainActor [model] in model?.fail(e) } }
    }

    func stop() { cancel.cancel() }

    func update(_ p: LineProgress) {
        progress = p
        liveMbps = p.liveMbps ?? 0
        guard let m = p.liveMbps else { return }
        switch p.phase {
        case .download: downCurve.append(m)
        case .upload: upCurve.append(m)
        default: break
        }
    }

    func finish(_ m: LineMeasurements) {
        measurements = m
        verdict = LineQualityVerdict.evaluate(m)
        finishedAt = Date()
        if let d = m.download { downCurve = d.intervals }
        if let u = m.upload { upCurve = u.intervals }
        running = false
    }

    func fail(_ error: Error) {
        if let e = error as? IPerf3Error, e == .cancelled { errorText = nil } else { errorText = error.localizedDescription }
        running = false
    }

    /// Gauge value for a direction while running: live in its own phase, the average once done.
    func gaugeValue(for phase: LinePhase) -> Double {
        let curve = phase == .download ? downCurve : upCurve
        guard let current = progress?.phase else { return 0 }
        if current == phase { return liveMbps }
        let steady = curve.dropFirst(2)
        let src = steady.isEmpty ? curve[...] : steady
        return src.isEmpty ? 0 : src.reduce(0, +) / Double(src.count)
    }
}

extension LineQualityVerdict {
    /// Big-figure split: ("9.31", "Gbit/s") or ("940", "Mbit/s").
    static func figure(_ mbps: Double) -> (value: String, unit: String) {
        mbps >= 1000 ? (String(format: "%.2f", mbps / 1000), "Gbit/s") : (String(format: "%.0f", mbps), "Mbit/s")
    }
}
