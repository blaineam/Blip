import SwiftUI

// The Line Quality screen — shared by the Mac Settings tab and the iPhone/iPad Speed tab.
// Point it at an iperf3 server (`iperf3 -s`, port 5201), pick the speed the cable run must carry,
// and it measures throughput both ways, UDP loss/jitter, latency, retransmits and the negotiated
// link speed, then answers "qualified / marginal / host-limited / not qualified" with the reasons.

@MainActor
final class LineQualityModel: ObservableObject {
    @Published var running = false
    @Published var progress: LineProgress?
    @Published var curve: [Double] = []
    @Published var measurements: LineMeasurements?
    @Published var verdict: LineVerdict?
    @Published var errorText: String?

    private var cancel = LineCancelToken()

    func start(_ config: LineTestConfig) {
        guard !running else { return }
        running = true; errorText = nil; verdict = nil; measurements = nil; curve = []; progress = nil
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

    fileprivate func update(_ p: LineProgress) {
        if progress?.phase != p.phase { curve = [] }
        progress = p
        if let m = p.liveMbps { curve.append(m) }
    }

    fileprivate func finish(_ m: LineMeasurements) {
        measurements = m
        verdict = LineQualityVerdict.evaluate(m)
        running = false
    }

    fileprivate func fail(_ error: Error) {
        if let e = error as? IPerf3Error, e == .cancelled { errorText = nil } else { errorText = error.localizedDescription }
        running = false
    }

    /// Plain-text report for the clipboard / share sheet.
    func report(host: String) -> String {
        guard let m = measurements, let v = verdict else { return "" }
        var out = ["Blip line test: \(host)", "\(v.title) (target \(m.target.label))", ""]
        if let l = m.link { out.append("Link: \(l.interface) \(l.speedMbps.map { LineQualityVerdict.mbpsText(Double($0)) } ?? "speed unknown")\(l.fullDuplex == true ? " full duplex" : "")") }
        if let d = m.download { out.append("Download: \(LineQualityVerdict.mbpsText(d.mbps)), \(d.streams) streams, retransmits \(d.retransmits.map(String.init) ?? "n/a")") }
        if let u = m.upload { out.append("Upload: \(LineQualityVerdict.mbpsText(u.mbps)), \(u.streams) streams, retransmits \(u.retransmits.map(String.init) ?? "n/a")") }
        if let l = m.latency { out.append(String(format: "Latency: avg %.2f ms, p99 %.2f ms, jitter %.2f ms, loss %.1f%%", l.avgMs, l.p99Ms, l.jitterMs, l.lossPercent)) }
        for (n, u) in [("UDP down", m.udpDownload), ("UDP up", m.udpUpload)] {
            if let u { out.append(String(format: "%@: %.3f%% loss, jitter %.3f ms at %@", n, u.lossPercent, u.jitterMs, LineQualityVerdict.mbpsText(u.offeredMbps))) }
        }
        out.append("")
        for f in v.findings { out.append("[\(f.severity == .fail ? "FAIL" : f.severity == .warn ? "WARN" : "ok")] \(f.message)") }
        return out.joined(separator: "\n")
    }
}

struct LineQualityView: View {
    @StateObject private var model = LineQualityModel()
    @AppStorage("lineTest.host") private var host = ""
    @AppStorage("lineTest.target") private var targetRaw = LineTarget.g10.rawValue
    @AppStorage("lineTest.streams") private var streams = 4
    @AppStorage("lineTest.minutes") private var minutes = 0   // 0 = quick, otherwise sustained minutes

    private var target: LineTarget { LineTarget(rawValue: targetRaw) ?? .g10 }
    private var config: LineTestConfig {
        var h = host.trimmingCharacters(in: .whitespaces)
        var port = 5201
        if let i = h.lastIndex(of: ":"), !h.contains("]"), h.filter({ $0 == ":" }).count == 1, let p = Int(h[h.index(after: i)...]) {
            port = p; h = String(h[..<i])
        }
        return LineTestConfig(host: h, port: port, target: target, streams: streams,
                              duration: minutes == 0 ? .quick : .custom(seconds: minutes * 60))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Qualify an Ethernet run. Start `iperf3 -s` on a device at the other end of the cable, then enter its address. Pick a lightly loaded one, such as a router or a spare computer: a busy NAS can run out of CPU first and cap the result.")
                .font(.footnote).foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                TextField("iperf3 server (host or host:port)", text: $host)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .accessibilityIdentifier("linetest.host")
                Picker("Target speed", selection: $targetRaw) {
                    ForEach(LineTarget.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Picker("Length", selection: $minutes) {
                        Text("Quick (40 s)").tag(0)
                        Text("2 min").tag(2)
                        Text("5 min").tag(5)
                        Text("10 min").tag(10)
                    }
                    Picker("Streams", selection: $streams) {
                        ForEach([1, 2, 4, 8, 16], id: \.self) { Text("\($0) streams").tag($0) }
                    }
                }
            }
            .disabled(model.running)

            HStack {
                if model.running {
                    Button(role: .destructive) { model.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                } else {
                    Button { model.start(config) } label: { Label("Run line test", systemImage: "cable.connector") }
                        .buttonStyle(.borderedProminent)
                        .disabled(config.host.isEmpty)
                        .accessibilityIdentifier("linetest.run")
                }
                if model.measurements != nil, !model.running {
                    #if os(iOS)
                    ShareLink(item: model.report(host: config.host)) { Label("Share", systemImage: "square.and.arrow.up") }
                    #else
                    Button { copyReport() } label: { Label("Copy report", systemImage: "doc.on.doc") }
                    #endif
                }
            }

            if model.running, let p = model.progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: p.fraction)
                    HStack {
                        Text(p.phase.title).font(.subheadline.weight(.medium))
                        Spacer()
                        if let m = p.liveMbps { Text(LineQualityVerdict.mbpsText(m)).monospacedDigit().font(.subheadline) }
                    }
                    if !model.curve.isEmpty { LineSparkline(values: model.curve).frame(height: 44) }
                }
            }

            if let e = model.errorText {
                Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
            }

            if let v = model.verdict, let m = model.measurements {
                LineVerdictCard(verdict: v, measurements: m)
            }
        }
        .padding(.vertical, 4)
    }

    #if os(macOS)
    private func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.report(host: config.host), forType: .string)
    }
    #endif
}

private struct LineSparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { geo in
            let top = max(values.max() ?? 1, 1)
            Path { p in
                for (i, v) in values.enumerated() {
                    let x = values.count > 1 ? geo.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0
                    let y = geo.size.height * (1 - CGFloat(v / top))
                    i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                }
            }
            .stroke(Color.teal, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }
}

struct LineVerdictCard: View {
    let verdict: LineVerdict
    let measurements: LineMeasurements

    private var tint: Color {
        switch verdict.overall { case .pass: return .green; case .marginal: return .orange; case .hostLimited: return .blue; case .fail: return .red }
    }
    private var icon: String {
        switch verdict.overall {
        case .pass: return "checkmark.seal.fill"; case .marginal: return "exclamationmark.triangle.fill"
        case .hostLimited: return "cpu"; case .fail: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(verdict.title, systemImage: icon)
                .font(.title3.weight(.semibold)).foregroundStyle(tint)
                .accessibilityIdentifier("linetest.verdict")

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                if let d = measurements.download { row("Download", LineQualityVerdict.mbpsText(d.mbps), d.retransmits.map { "\($0) retransmits" }) }
                if let u = measurements.upload { row("Upload", LineQualityVerdict.mbpsText(u.mbps), u.retransmits.map { "\($0) retransmits" }) }
                if let l = measurements.latency {
                    row("Latency", String(format: "%.2f ms avg", l.avgMs), String(format: "p99 %.2f · jitter %.2f · loss %.0f%%", l.p99Ms, l.jitterMs, l.lossPercent))
                }
                if let u = measurements.udpDownload { row("UDP down", String(format: "%.3f%% loss", u.lossPercent), String(format: "jitter %.3f ms", u.jitterMs)) }
                if let u = measurements.udpUpload { row("UDP up", String(format: "%.3f%% loss", u.lossPercent), String(format: "jitter %.3f ms", u.jitterMs)) }
                if let k = measurements.link {
                    row("Link", k.speedMbps.map { LineQualityVerdict.mbpsText(Double($0)) } ?? "—",
                        "\(k.interface)\(k.fullDuplex == true ? " · full duplex" : "")")
                }
            }
            .font(.footnote)

            Divider()
            ForEach(verdict.findings.filter { $0.severity != .pass || $0.category == .info || $0.code.hasPrefix("udp.loss") }) { f in
                Label {
                    Text(f.message).font(.footnote).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: f.severity == .fail ? "xmark.circle.fill" : f.severity == .warn ? "exclamationmark.circle.fill" : "info.circle")
                        .foregroundStyle(f.severity == .fail ? .red : f.severity == .warn ? .orange : .secondary)
                }
            }
            if verdict.findings.allSatisfy({ $0.severity == .pass }) {
                Text("Every check passed: link speed, duplex, retransmits, UDP loss and jitter, latency and stability.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func row(_ name: LocalizedStringKey, _ value: String, _ detail: String?) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).monospacedDigit().fontWeight(.medium)
            Text(detail ?? "").foregroundStyle(.secondary)
        }
    }
}
