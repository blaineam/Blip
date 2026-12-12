import Foundation
import Combine

// The mobile speed tester, second edition.
//
// The first edition read URLSession.AsyncBytes ONE BYTE AT A TIME to count throughput — the
// iterator overhead CPU-capped the whole test at ~25 Mbps on a 10-gig LAN (reported from the
// field within the hour). Counting now happens where the Mac's does: in a URLSession delegate's
// didReceive-data callback, which sees whole buffers.
//
// Two sources, mirroring the Mac:
//   .publicWidget — OpenSpeedTest's hosted test via the ported invisible-WKWebView runner.
//   .custom       — a self-hosted OpenSpeedTest server (address lives in Settings).
// History is capped and stored in the App Group so the widget can show the latest.

struct MobileSpeedResult: Identifiable, Sendable, Codable, Equatable {
    var id = UUID()
    let downMbps: Double
    let upMbps: Double?
    let pingMs: Double?           // UNLOADED latency (idle line, before the transfer)
    let date: Date
    let interface: String
    let source: String            // "OpenSpeedTest" / server host
    // Second-edition fields (optional: pre-existing history decodes with nil).
    var loadedPingMs: Double?     // latency DURING the download — bufferbloat, the honest number
    var downCurve: [Double]?      // live Mbps samples, downsampled for charts/share cards
    var upCurve: [Double]?
}

enum SpeedSource: String, CaseIterable, Identifiable {
    case publicWidget, custom
    var id: String { rawValue }
    var label: String { self == .publicWidget ? String(localized: "OpenSpeedTest (public)") : String(localized: "My server") }
}

@MainActor
final class MobileSpeedTester: ObservableObject {
    enum Phase: Equatable { case idle, connecting, download, upload, done, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var liveMbps: Double = 0
    @Published private(set) var downCurve: [Double] = []
    @Published private(set) var upCurve: [Double] = []
    @Published private(set) var lastResult: MobileSpeedResult?
    @Published private(set) var history: [MobileSpeedResult] = []
    @Published var source: SpeedSource {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "mobile.speed.source") }
    }

    static let maxHistory = 10
    /// Seams for tests: the self-hosted run's per-direction duration, and whether the ICMP
    /// latency probes (which reach the public internet) run at all.
    static var transferSeconds: (down: Double, up: Double) = (8, 8)
    static var latencyProbesEnabled = true
    private var task: Task<Void, Never>?
    private var publicRunner: OpenSpeedTestWidgetRunner?

    init() {
        source = SpeedSource(rawValue: UserDefaults.standard.string(forKey: "mobile.speed.source") ?? "") ?? .publicWidget
        history = Self.loadHistory()
        lastResult = history.last
    }

    var isRunning: Bool {
        switch phase { case .connecting, .download, .upload: return true; default: return false }
    }

    /// The configured self-hosted server (Settings owns the value).
    static var customServer: String {
        UserDefaults.standard.string(forKey: "mobile.speed.server") ?? ""
    }

    func toggle(interface: String) { isRunning ? cancel() : start(interface: interface) }

    /// Set when a manual run was refused because today's free speed tests (2 a day, Blip Pro
    /// lifts the limit) are spent. The Speed tab shows the message and an Unlock button.
    @Published private(set) var freeRunsSpent = false

    /// The Speed tab's run button: counts the run against the free daily allowance first and
    /// does not start when it is spent. `start(interface:)` itself is ungated (Shortcuts, which
    /// are Pro already, and tests use it).
    func toggleCounted(interface: String) {
        if isRunning { cancel(); return }
        guard MobilePro.consumeSpeedRun(.internet) else { freeRunsSpent = true; return }
        freeRunsSpent = false
        start(interface: interface)
    }

    func cancel() {
        task?.cancel()
        loadedProbeTask?.cancel(); loadedProbeTask = nil
        publicRunner?.cancel(); publicRunner = nil
        phase = .idle
        liveMbps = 0
    }

    func start(interface: String) {
        guard !isRunning else { return }
        liveMbps = 0
        downCurve = []
        upCurve = []
        unloadedPing = nil
        loadedSamples = []
        switch source {
        case .publicWidget: startPublic(interface: interface)
        case .custom: startCustom(interface: interface)
        }
    }

    // MARK: - Latency (unloaded before the run, loaded during the download)

    private var unloadedPing: Double?
    private var loadedSamples: [Double] = []
    private(set) var loadedProbeTask: Task<Void, Never>?

    /// Median of a burst of ICMP probes to the ping target — cheap, honest.
    private static func medianPing(count: Int, spacingMs: UInt64) async -> Double? {
        guard latencyProbesEnabled else { return nil }
        guard let addr = try? ICMPBackend.resolve(NetworkTargets.ping) else { return nil }
        var rtts: [Double] = []
        for i in 0..<count {
            if Task.isCancelled { break }
            if let r = try? ICMPBackend.probe(addr, nil, UInt16(4000 + i), 1) {
                rtts.append(r.rttMs)
            }
            try? await Task.sleep(nanoseconds: spacingMs * 1_000_000)
        }
        guard !rtts.isEmpty else { return nil }
        return rtts.sorted()[rtts.count / 2]
    }

    private func measureUnloaded() async {
        unloadedPing = await Self.medianPing(count: 5, spacingMs: 120)
    }

    /// Sample latency continuously while the transfer saturates the line.
    private func startLoadedProbes() {
        guard Self.latencyProbesEnabled else { return }
        loadedProbeTask = Task { [weak self] in
            guard let addr = try? ICMPBackend.resolve(NetworkTargets.ping) else { return }
            var seq: UInt16 = 5000
            while !Task.isCancelled {
                seq &+= 1
                if let r = try? ICMPBackend.probe(addr, nil, seq, 1) {
                    await MainActor.run { [weak self] in self?.loadedSamples.append(r.rttMs) }
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }

    private func stopLoadedProbes() {
        loadedProbeTask?.cancel(); loadedProbeTask = nil
    }

    private var loadedPing: Double? {
        guard !loadedSamples.isEmpty else { return nil }
        return loadedSamples.sorted()[loadedSamples.count / 2]
    }

    private func captureLive(_ mbps: Double, upload: Bool) {
        liveMbps = mbps
        if upload { upCurve.append(mbps); if upCurve.count > 240 { upCurve.removeFirst() } }
        else { downCurve.append(mbps); if downCurve.count > 240 { downCurve.removeFirst() } }
    }

    static func downsample(_ values: [Double], to target: Int = 80) -> [Double]? {
        guard !values.isEmpty else { return nil }
        guard values.count > target else { return values }
        let stride = Double(values.count) / Double(target)
        return (0..<target).map { values[min(values.count - 1, Int(Double($0) * stride))] }
    }

    // MARK: - Public widget (ported runner)

    private func startPublic(interface: String) {
        #if DEBUG
        if UITestMode.isActive { startUITestRun(interface: interface, source: "OpenSpeedTest"); return }
        #endif
        phase = .connecting
        let runner = OpenSpeedTestWidgetRunner()
        publicRunner = runner
        task = Task { [weak self] in
            do {
                await self?.measureUnloaded()
                self?.startLoadedProbes()
                let r = try await runner.run { isUpload, mbps in
                    guard let self else { return }
                    if isUpload && self.phase != .upload { self.stopLoadedProbes() }
                    self.phase = isUpload ? .upload : .download
                    if let mbps { self.captureLive(mbps, upload: isUpload) }
                }
                await MainActor.run {
                    guard let self else { return }
                    self.stopLoadedProbes()
                    // Prefer our own idle measurement; the widget's ping (taken by the page
                    // pre-transfer) is the fallback.
                    self.record(down: r.down, up: r.up, ping: self.unloadedPing ?? r.ping,
                                interface: interface, source: "OpenSpeedTest")
                }
            } catch is CancellationError {
            } catch {
                await MainActor.run {
                    self?.stopLoadedProbes()
                    self?.phase = .failed(Self.describe(error))
                }
            }
            await MainActor.run { self?.publicRunner = nil }
        }
    }

    static func describe(_ error: Error) -> String {
        if let e = error as? OpenSpeedTestWidgetRunner.RunError {
            switch e {
            case .loadFailed: return String(localized: "Couldn't load the OpenSpeedTest widget.")
            case .timedOut: return String(localized: "The public test timed out.")
            case .noResult: return String(localized: "The test finished without a result.")
            case .cancelled: return String(localized: "Cancelled.")
            }
        }
        return (error as NSError).localizedDescription
    }


    // MARK: - Server address rules (App Transport Security)

    struct ServerAddressError: Error { let message: String }

    /// True for hosts App Transport Security's local-networking exception covers: IP literals,
    /// `.local` names and single-label names. Only these may use plain HTTP.
    static func isLocalHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h.hasSuffix(".local") || !h.contains(".") { return true }
        if h.contains(":") { return true } // IPv6 literal
        let parts = h.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    /// Turns what the user typed into a server URL. A bare address gets `http://` on the local
    /// network and `https://` anywhere else; an explicit `http://` to a public name is refused
    /// instead of silently sending test traffic unencrypted over the internet.
    static func resolveServerURL(_ typed: String) -> Result<URL, ServerAddressError> {
        var base = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicit = base.lowercased().hasPrefix("http://") || base.lowercased().hasPrefix("https://")
        if !explicit {
            let host = base.split(separator: "/").first.map(String.init) ?? base
            let bare = host.hasPrefix("[") ? host : (host.split(separator: ":").first.map(String.init) ?? host)
            base = (isLocalHost(bare) ? "http://" : "https://") + base
        }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base), let host = url.host, !host.isEmpty else {
            return .failure(ServerAddressError(message: "That server address isn't a URL."))
        }
        if url.scheme?.lowercased() == "http", !isLocalHost(host) {
            return .failure(ServerAddressError(message: "Plain http:// is only allowed for servers on your local network. Use https:// for \(host)."))
        }
        return .success(url)
    }

    // MARK: - Self-hosted server (delegate-counted HTTP)

    private func startCustom(interface: String) {
        var base = Self.customServer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            phase = .failed("Set your server address in Settings first."); return
        }
        while base.hasSuffix("/") { base.removeLast() }
        let baseURL: URL
        switch Self.resolveServerURL(base) {
        case .success(let url): baseURL = url
        case .failure(let e): phase = .failed(e.message); return
        }
        #if DEBUG
        if UITestMode.isActive { startUITestRun(interface: interface, source: baseURL.host ?? "custom"); return }
        #endif

        phase = .connecting
        task = Task { [weak self] in
            do {
                await self?.measureUnloaded()
                await MainActor.run { self?.phase = .download; self?.startLoadedProbes() }
                let down = try await ThroughputRun.download(baseURL: baseURL, seconds: Self.transferSeconds.down, streams: 4) { mbps in
                    Task { @MainActor in self?.captureLive(mbps, upload: false) }
                }
                guard !Task.isCancelled else { return }
                // A server that never delivered a byte (wrong address, 404s) is a failure, not a 0 Mbps result.
                guard down > 0 else {
                    await MainActor.run {
                        self?.stopLoadedProbes()
                        self?.phase = .failed(Self.describe(OpenSpeedTestWidgetRunner.RunError.noResult))
                    }
                    return
                }
                await MainActor.run { self?.stopLoadedProbes(); self?.phase = .upload; self?.liveMbps = 0 }
                let up = try await ThroughputRun.upload(baseURL: baseURL, seconds: Self.transferSeconds.up, streams: 3) { mbps in
                    Task { @MainActor in self?.captureLive(mbps, upload: true) }
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.record(down: down, up: up, ping: self.unloadedPing,
                                interface: interface, source: baseURL.host ?? "custom")
                }
            } catch is CancellationError {
            } catch {
                await MainActor.run {
                    self?.stopLoadedProbes()
                    self?.phase = .failed((error as NSError).localizedDescription)
                }
            }
        }
    }

    #if DEBUG
    /// UI-test stand-in for a transfer: no network, the real phases on a short schedule, then
    /// a canned 905/812 Mbps result through `record` (or a failure for -UITestSpeedOutcome fail).
    private func startUITestRun(interface: String, source: String) {
        phase = .connecting
        let fail = UITestMode.value("UITestSpeedOutcome") == "fail"
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, !Task.isCancelled else { return }
            if fail { self.phase = .failed("Server unreachable"); return }
            self.unloadedPing = 14
            self.phase = .download
            for mbps in [310.0, 702, 905] {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
                self.captureLive(mbps, upload: false)
            }
            self.loadedSamples = [33]
            self.phase = .upload
            for mbps in [280.0, 640, 812] {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
                self.captureLive(mbps, upload: true)
            }
            self.record(down: 905, up: 812, ping: self.unloadedPing, interface: interface, source: source)
        }
    }
    #endif

    // MARK: - Result plumbing

    private func record(down: Double, up: Double?, ping: Double?, interface: String, source: String) {
        var result = MobileSpeedResult(downMbps: down, upMbps: up, pingMs: ping,
                                       date: Date(), interface: interface, source: source)
        result.loadedPingMs = loadedPing
        result.downCurve = Self.downsample(downCurve)
        result.upCurve = Self.downsample(upCurve)
        lastResult = result
        phase = .done
        liveMbps = 0
        history.append(result)
        if history.count > Self.maxHistory { history.removeFirst(history.count - Self.maxHistory) }
        Self.saveHistory(history)
        MobileSharedStore.write(speed: .init(downMbps: down, upMbps: up, date: result.date, interface: interface,
                                             pingMs: result.pingMs, loadedPingMs: result.loadedPingMs))
    }

    private static func loadHistory() -> [MobileSpeedResult] {
        guard let data = MobileSharedStore.defaults.data(forKey: "speed.history") else { return [] }
        return (try? JSONDecoder().decode([MobileSpeedResult].self, from: data)) ?? []
    }
    private static func saveHistory(_ h: [MobileSpeedResult]) {
        if let data = try? JSONEncoder().encode(h) {
            MobileSharedStore.defaults.set(data, forKey: "speed.history")
        }
    }
}

// MARK: - Delegate-counted transfer engine

/// Byte counting in `urlSession(_:dataTask:didReceive:)` — whole buffers, zero per-byte cost.
enum ThroughputRun {
    static func download(baseURL: URL, seconds: Double, streams: Int,
                         live: @escaping @Sendable (Double) -> Void) async throws -> Double {
        let counter = LiveCounter(live: live)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<streams {
                group.addTask {
                    let delegate = CountingDelegate(counter: counter)
                    let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
                    defer { session.invalidateAndCancel() }
                    while counter.elapsed < seconds && !Task.isCancelled {
                        var comps = URLComponents(url: baseURL.appendingPathComponent("downloading"), resolvingAgainstBaseURL: false)!
                        comps.queryItems = [.init(name: "n", value: "\(Int.random(in: 1...9_999_999))"),
                                            .init(name: "ckSize", value: "50")]
                        var req = URLRequest(url: comps.url!)
                        req.timeoutInterval = 15
                        req.setValue("no-store", forHTTPHeaderField: "Cache-Control")
                        // One streamed request; the delegate counts every buffer as it lands.
                        do { try await delegate.run(req, in: session, budgetEnd: counter.start + seconds) }
                        catch { if Task.isCancelled { break } else { throw error } }
                    }
                }
            }
            try await group.waitForAll()
        }
        return counter.finalMbps()
    }

    static func upload(baseURL: URL, seconds: Double, streams: Int,
                       live: @escaping @Sendable (Double) -> Void) async throws -> Double? {
        let counter = LiveCounter(live: live)
        let payload = Data(repeating: 0x42, count: 8 << 20)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<streams {
                group.addTask {
                    while counter.elapsed < seconds && !Task.isCancelled {
                        var req = URLRequest(url: baseURL.appendingPathComponent("upload"))
                        req.httpMethod = "POST"
                        req.timeoutInterval = 15
                        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                        // Only a completed 2xx upload counts — a refused or dropped request moved nothing.
                        if let (_, response) = try? await URLSession.shared.upload(for: req, from: payload),
                           let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                            counter.add(payload.count)
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        let mbps = counter.finalMbps()
        return mbps > 0 ? mbps : nil
    }
}

final class LiveCounter: @unchecked Sendable {
    let start = CFAbsoluteTimeGetCurrent()
    private let lock = NSLock()
    private var bytes = 0
    private var lastReport = 0.0
    private let live: @Sendable (Double) -> Void
    init(live: @escaping @Sendable (Double) -> Void) { self.live = live }

    var elapsed: Double { CFAbsoluteTimeGetCurrent() - start }

    func add(_ n: Int) {
        lock.lock()
        bytes += n
        let now = CFAbsoluteTimeGetCurrent()
        let doReport = now - lastReport > 0.25
        if doReport { lastReport = now }
        let mbps = Double(bytes) * 8 / max(now - start, 0.2) / 1_000_000
        lock.unlock()
        if doReport { live(mbps) }
    }

    func finalMbps() -> Double {
        lock.lock(); defer { lock.unlock() }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        guard elapsed > 0.5 else { return 0 }
        return Double(bytes) * 8 / elapsed / 1_000_000
    }
}

final class CountingDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let counter: LiveCounter
    private var continuation: CheckedContinuation<Void, Error>?
    private var budgetEnd: Double = .infinity
    private var task: URLSessionDataTask?
    private var rejected: Error?

    init(counter: LiveCounter) { self.counter = counter }

    func run(_ request: URLRequest, in session: URLSession, budgetEnd: Double) async throws {
        self.budgetEnd = budgetEnd
        rejected = nil
        return try await withCheckedThrowingContinuation { cont in
            continuation = cont
            let t = session.dataTask(with: request)
            task = t
            t.resume()
        }
    }

    /// A non-2xx answer (wrong address, a 404 page) is not a speed test: its error body must not
    /// be counted as throughput.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            rejected = URLError(.badServerResponse)
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        counter.add(data.count)
        if CFAbsoluteTimeGetCurrent() > budgetEnd { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let cont = continuation; continuation = nil
        if let rejected {
            cont?.resume(throwing: rejected)
        } else if let error, (error as NSError).code != NSURLErrorCancelled {
            cont?.resume(throwing: error)
        } else {
            cont?.resume()   // budget-cancel is a normal end
        }
    }
}
