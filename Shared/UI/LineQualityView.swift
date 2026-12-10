import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
#endif

// The cable speed test (Line Test) screen — the local sibling of the internet speed test.
// Used by the Mac window and the iPhone/iPad Speed tab. One big Go button once a server is set,
// live gauges + graph while it runs, and a result with the verdict, figures against the target,
// the per-second graph, latency/jitter/loss tiles and the link badge. Settings stay here, behind
// a disclosure; the Settings window keeps configuration only.

extension LineVerdict.Overall {
    /// Pass is green, host-limited blue, fail red. Marginal is purple: no yellow or amber anywhere.
    var tint: Color {
        switch self { case .pass: return .green; case .marginal: return .purple; case .hostLimited: return .blue; case .fail: return .red }
    }
    var icon: String {
        switch self {
        case .pass: return "checkmark.seal.fill"; case .marginal: return "exclamationmark.triangle.fill"
        case .hostLimited: return "cpu"; case .fail: return "xmark.octagon.fill"
        }
    }
}

struct LineQualityView: View {
    @ObservedObject var model: LineQualityModel
    @State private var showOptions = false

    var body: some View {
        VStack(spacing: 18) {
            if model.running {
                runningView
            } else {
                if model.measurements == nil { setupView } else { resultView }
            }
            if let e = model.errorText {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                    .accessibilityIdentifier("linetest.error")
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.25), value: model.running)
    }

    // MARK: Setup — server, Go, options

    private var setupView: some View {
        VStack(spacing: 18) {
            Image(systemName: "cable.connector")
                .font(.system(size: 34)).foregroundStyle(.teal)
            Text("Test the cable between two devices on your network, up to 10 Gbit/s.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            serverField
            goButton
            optionsDisclosure
            Text("Start `iperf3 -s` on a device at the other end of the cable. A lightly loaded one, such as a router or a spare computer, works best: a busy NAS can run out of CPU first and cap the result.")
                .font(.footnote).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
    }

    private var serverField: some View {
        HStack(spacing: 8) {
            Image(systemName: "server.rack").foregroundStyle(.secondary)
            TextField("iperf3 server (host or host:port)", text: $model.host)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
                .onSubmit { if model.canStart { model.start() } }
                .accessibilityIdentifier("linetest.host")
            if !model.recent.isEmpty {
                Menu {
                    Section("Recent servers") {
                        ForEach(model.recent, id: \.self) { s in Button(s) { model.useRecent(s) } }
                    }
                    Button("Clear recent servers", role: .destructive) { model.forgetRecent() }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityIdentifier("linetest.recent")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var goButton: some View {
        Button { model.start() } label: {
            Text("Go")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 128, height: 128)
                .background(Circle().fill(LinearGradient(colors: [.teal, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
                .shadow(color: .teal.opacity(model.canStart ? 0.35 : 0), radius: 12, y: 4)
                .opacity(model.canStart ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!model.canStart)
        .accessibilityIdentifier("linetest.run")
    }

    private var optionsDisclosure: some View {
        DisclosureGroup(isExpanded: $showOptions) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Target speed", selection: $model.targetRaw) {
                    ForEach(LineTarget.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Picker("Length", selection: $model.minutes) {
                        Text("Quick (40 s)").tag(0)
                        Text("2 min").tag(2)
                        Text("5 min").tag(5)
                        Text("10 min").tag(10)
                    }
                    Picker("Streams", selection: $model.streams) {
                        ForEach([1, 2, 4, 8, 16], id: \.self) { Text("\($0) streams").tag($0) }
                    }
                }
                TextField("Label for the share card (optional)", text: $model.label)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("linetest.label")
            }
            .padding(.top, 8)
        } label: {
            Text("Options").font(.callout.weight(.medium))
        }
        .accessibilityIdentifier("linetest.options")
    }

    // MARK: Running — gauges, graph, phase

    private var runningView: some View {
        VStack(spacing: 16) {
            HStack(spacing: 20) {
                LineGauge(value: model.gaugeValue(for: .download), maxValue: model.target.mbps, tint: .teal,
                          title: "Download", active: model.progress?.phase == .download)
                LineGauge(value: model.gaugeValue(for: .upload), maxValue: model.target.mbps, tint: .orange,
                          title: "Upload", active: model.progress?.phase == .upload)
            }
            VStack(spacing: 6) {
                ProgressView(value: model.progress?.fraction ?? 0)
                    .tint(.teal)
                HStack {
                    Text(model.progress?.phase.title ?? String(localized: "Checking the link"))
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("linetest.phase")
                    Spacer()
                    if let f = model.progress?.fraction { Text("\(Int(f * 100))%").monospacedDigit().font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            LineGraph(down: model.downCurve, up: model.upCurve, height: 90)
            Button(role: .destructive) { model.stop() } label: {
                Text("Stop").frame(maxWidth: 160)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("linetest.stop")
        }
    }

    // MARK: Result

    @ViewBuilder
    private var resultActions: some View {
        LineShareControls(model: model)
        Button { model.start() } label: { Label("Test again", systemImage: "arrow.clockwise").lineLimit(1).fixedSize() }
            .buttonStyle(.borderedProminent).tint(.teal)
            .disabled(!model.canStart)
            .accessibilityIdentifier("linetest.run")
        Button { model.clearResult() } label: { Text("Change server").lineLimit(1).fixedSize() }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("linetest.change")
    }

    @ViewBuilder
    private var resultView: some View {
        if let v = model.verdict, let m = model.measurements {
            LineResultView(verdict: v, measurements: m, date: model.finishedAt ?? Date())
            // One row when it fits; otherwise (narrow phones, long translations) the buttons stack
            // instead of a label wrapping inside its pill.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { resultActions }
                VStack(alignment: .leading, spacing: 10) { resultActions }
            }
        }
    }
}

// MARK: - Gauge

struct LineGauge: View {
    let value: Double
    let maxValue: Double
    let tint: Color
    let title: LocalizedStringKey
    var active = false
    var size: CGFloat = 140

    private var fraction: Double { maxValue > 0 ? min(1, value / maxValue) : 0 }

    var body: some View {
        let f = LineQualityVerdict.figure(value)
        VStack(spacing: 6) {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(tint.opacity(0.15), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .animation(.easeOut(duration: 0.5), value: fraction)
                VStack(spacing: 0) {
                    Text(value > 0 ? f.value : "—")
                        .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(f.unit).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: size, height: size)
            Text(title).font(.footnote.weight(active ? .bold : .regular))
                .foregroundStyle(active ? tint : .secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Throughput graph with its legend.
struct LineGraph: View {
    let down: [Double]
    let up: [Double]
    var height: CGFloat = 90

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if down.isEmpty && up.isEmpty {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.3)).frame(height: height)
            } else {
                DualCurveChart(down: down, up: up, height: height)
            }
            HStack(spacing: 12) {
                Label("download", systemImage: "arrow.down").foregroundStyle(.teal)
                Label("upload", systemImage: "arrow.up").foregroundStyle(.orange)
                Spacer()
            }
            .font(.caption2)
        }
    }
}

// MARK: - Result

struct LineResultView: View {
    let verdict: LineVerdict
    let measurements: LineMeasurements
    var date: Date = Date()

    private var tint: Color { verdict.overall.tint }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let d = measurements.download { LineFigureBar(direction: "Download", icon: "arrow.down", color: .teal, result: d, target: measurements.target) }
            if let u = measurements.upload { LineFigureBar(direction: "Upload", icon: "arrow.up", color: .orange, result: u, target: measurements.target) }
            LineGraph(down: measurements.download?.intervals ?? [], up: measurements.upload?.intervals ?? [], height: 80)
            tiles
            reasons
        }
        .padding(16)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Label(verdict.title, systemImage: verdict.overall.icon)
                    .font(.title3.weight(.semibold)).foregroundStyle(tint)
                    .accessibilityIdentifier("linetest.verdict")
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let badge = linkBadge {
                Label(badge, systemImage: measurements.boundToWired ? "cable.connector" : "network")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                    .accessibilityIdentifier("linetest.link")
            }
        }
    }

    private var linkBadge: String? {
        guard let k = measurements.link, let s = k.speedMbps else { return nil }
        let speed = LineQualityVerdict.mbpsText(Double(s))
        switch k.fullDuplex {
        case true?: return String(localized: "\(speed) · full duplex")
        case false?: return String(localized: "\(speed) · half duplex")
        default: return speed
        }
    }

    private var tiles: some View {
        let lossWorst = [measurements.latency?.lossPercent, measurements.udpDownload?.lossPercent, measurements.udpUpload?.lossPercent]
            .compactMap { $0 }.max()
        let retrans: Int? = {
            let a = [measurements.download?.retransmits, measurements.upload?.retransmits].compactMap { $0 }
            return a.isEmpty ? nil : a.reduce(0, +)
        }()
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
            if let l = measurements.latency {
                tile("Latency", String(format: "%.2f ms", l.avgMs))
                tile("Jitter", String(format: "%.2f ms", l.jitterMs))
            }
            if let p = lossWorst { tile("Loss", String(format: "%.2f%%", p)) }
            tile("Retransmits", retrans.map(String.init) ?? "—")
        }
    }

    private func tile(_ name: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit()
                .minimumScaleFactor(0.7).lineLimit(1)
            Text(name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private var reasons: some View {
        VStack(alignment: .leading, spacing: 6) {
            let shown = verdict.findings.filter { $0.severity != .pass || $0.category == .info || $0.code.hasPrefix("udp.loss") }
            ForEach(shown) { f in
                // A host/server limit is not the cable's fault: never red (the overall verdict reads host-limited).
                let notCable = f.category == .host || f.category == .server
                let alarming = f.severity == .fail && !notCable
                Label {
                    Text(f.message).font(.footnote).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: alarming ? "xmark.circle.fill" : f.severity == .pass ? "info.circle" : "exclamationmark.circle.fill")
                        .foregroundStyle(alarming ? .red : f.severity == .pass ? .secondary : .purple)
                }
            }
            if verdict.findings.allSatisfy({ $0.severity == .pass }) {
                Text("Every check passed: link speed, duplex, retransmits, UDP loss and jitter, latency and stability.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// One direction's big figure with a bar against the target. The tick marks what a healthy run must reach.
struct LineFigureBar: View {
    let direction: LocalizedStringKey
    let icon: String
    let color: Color
    let result: LineTCPResult
    let target: LineTarget

    var body: some View {
        let f = LineQualityVerdict.figure(result.mbps)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: icon).foregroundStyle(color)
                Text(f.value).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(f.unit).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(direction).font(.footnote).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(color).frame(width: max(6, w * min(1, result.mbps / target.mbps)))
                    Rectangle().fill(.primary.opacity(0.6)).frame(width: 2, height: 14)
                        .offset(x: w * min(1, target.throughputPass / target.mbps) - 1)
                }
            }
            .frame(height: 8)
        }
    }
}

// MARK: - Share

/// The picture and the text, sent together. Transferable so ShareLink offers both.
struct LineSharePayload: Transferable {
    let png: Data
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
        ProxyRepresentation { (p: LineSharePayload) in p.text }
    }
}

enum LineShareRenderer {
    @MainActor
    static func png(_ card: LineShareCard, width: CGFloat = 720) -> Data? {
        let r = ImageRenderer(content: LineShareCardView(card: card).frame(width: width).environment(\.colorScheme, .dark))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

struct LineShareControls: View {
    @ObservedObject var model: LineQualityModel

    var body: some View {
        if let card = model.card, let png = LineShareRenderer.png(card) {
            let payload = LineSharePayload(png: png, text: card.text)
            #if os(macOS)
            Menu {
                Button { copyImage(png) } label: { Label("Copy image", systemImage: "doc.on.doc") }
                Button { savePNG(png) } label: { Label("Save PNG…", systemImage: "square.and.arrow.down") }
                ShareLink(item: payload, preview: SharePreview(card.verdictTitle)) {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .menuStyle(.borderedButton).fixedSize()
            .accessibilityIdentifier("linetest.share")
            #else
            ShareLink(item: payload, preview: SharePreview(card.verdictTitle)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("linetest.share")
            #endif
        }
    }

    #if os(macOS)
    private func copyImage(_ png: Data) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        if let img = NSImage(data: png) { pb.writeObjects([img]) }
    }

    private func savePNG(_ png: Data) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Blip cable speed test.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? png.write(to: url)
    }
    #endif
}

/// The card itself. Figures only: see `LineShareCard` for what is deliberately left out.
struct LineShareCardView: View {
    let card: LineShareCard

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Blip", systemImage: "waveform.path.ecg").font(.title3.weight(.bold))
                Spacer()
                if let l = card.label { Text(l).font(.callout).foregroundStyle(.secondary) }
            }
            HStack(spacing: 10) {
                Image(systemName: card.overall.icon).font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.verdictTitle).font(.title2.weight(.bold))
                    Text("Cable speed test · target \(card.targetLabel)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(card.overall.tint)
            HStack(spacing: 28) {
                big("arrow.down", card.downMbps, .teal)
                big("arrow.up", card.upMbps, .orange)
                Spacer()
            }
            if !card.downCurve.isEmpty || !card.upCurve.isEmpty {
                DualCurveChart(down: card.downCurve, up: card.upCurve, height: 70)
            }
            HStack(spacing: 14) {
                if let l = card.linkText { Label(l, systemImage: card.wiredAdapter ? "cable.connector" : "network") }
                if let a = card.latencyAvgMs { Label(String(format: "%.2f ms", a), systemImage: "clock") }
                if let p = card.lossPercent { Label(String(format: String(localized: "%.2f%% loss"), p), systemImage: "waveform.badge.exclamationmark") }
                Spacer()
            }
            .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Text(card.date.formatted(date: .abbreviated, time: .shortened))
                Spacer()
                Text("wemiller.com/apps/blip")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(28)
        .background(Color(red: 0.07, green: 0.11, blue: 0.13))
        .foregroundStyle(.white)
    }

    private func big(_ icon: String, _ mbps: Double?, _ color: Color) -> some View {
        let f = mbps.map { LineQualityVerdict.figure($0) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: icon).foregroundStyle(color)
                Text(f?.value ?? "—").font(.system(size: 54, weight: .bold, design: .rounded))
            }
            Text(f?.unit ?? "").font(.callout).foregroundStyle(.secondary)
        }
    }
}
