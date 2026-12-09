import SwiftUI

// "Cable Speed Test" in the Network panel — the local sibling of the internet Speed Test above it.
// The panel is narrow, so it holds the essentials (server, Start, live figure, last verdict) and
// opens the full window (gauges, graph, result, share) from the same persistent model.

struct LineTestSection: View {
    @ObservedObject var model: LineQualityModel
    var onOpenWindow: () -> Void

    @AppStorage("netLineTestExpanded") private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cable.connector").font(.system(size: 10)).foregroundStyle(.teal)
                    Text("Cable Speed Test").font(.system(size: 11, weight: .medium))
                        .accessibilityIdentifier("detail.network.line.toggle")
                    Spacer()
                    if let v = model.verdict, !expanded {
                        Image(systemName: v.overall.icon).font(.system(size: 9)).foregroundStyle(v.overall.tint)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded { content }
        }
    }

    @ViewBuilder
    private var content: some View {
        HStack(spacing: 4) {
            TextField("iperf3 server (host or host:port)", text: $model.host)
                .textFieldStyle(.roundedBorder).controlSize(.small).font(.system(size: 10))
                .onSubmit { if model.canStart { model.start() } }
                .disabled(model.running)
                .accessibilityIdentifier("detail.network.line.host")
            if !model.recent.isEmpty {
                Menu {
                    ForEach(model.recent, id: \.self) { s in Button(s) { model.useRecent(s) } }
                } label: { Image(systemName: "clock.arrow.circlepath") }
                .menuStyle(.borderlessButton).fixedSize()
            }
        }

        HStack {
            if model.running {
                Button { model.stop() } label: {
                    Text("Cancel").font(.system(size: 10, weight: .medium)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                Spacer()
                ProgressView().controlSize(.small)
            } else {
                Button { model.start() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").font(.system(size: 8))
                        Text("Run Test").font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(model.canStart ? Color.blue : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(!model.canStart)
                .accessibilityIdentifier("detail.network.line.run")
                Spacer()
                Button { onOpenWindow() } label: {
                    Text("Open full view").font(.system(size: 9))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.network.line.open")
            }
        }

        if model.running, let p = model.progress {
            VStack(alignment: .leading, spacing: 3) {
                ProgressView(value: p.fraction).controlSize(.small)
                HStack {
                    Text(p.phase.title).font(.system(size: 10, weight: .medium))
                    Spacer()
                    if let m = p.liveMbps { Text(LineQualityVerdict.mbpsText(m)).font(.system(size: 10, design: .monospaced)) }
                }
            }
            if !model.downCurve.isEmpty || !model.upCurve.isEmpty {
                DualCurveChart(down: model.downCurve, up: model.upCurve, height: 32)
            }
        }

        if let e = model.errorText {
            Text(e).font(.system(size: 9)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }

        if !model.running, let v = model.verdict, let m = model.measurements {
            VStack(alignment: .leading, spacing: 4) {
                Label(v.title, systemImage: v.overall.icon)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(v.overall.tint)
                HStack(spacing: 10) {
                    if let d = m.download { column("arrow.down", .teal, d.mbps) }
                    if let u = m.upload { column("arrow.up", .orange, u.mbps) }
                    Spacer()
                }
            }
        }
    }

    private func column(_ icon: String, _ color: Color, _ mbps: Double) -> some View {
        let f = LineQualityVerdict.figure(mbps)
        return HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 9)).foregroundStyle(color)
            Text(f.value).font(.system(size: 13, weight: .semibold, design: .rounded))
            Text(f.unit).font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
}

/// The full Cable Speed Test window (opened from the panel section), sharing its model.
struct LineTestWindowView: View {
    @ObservedObject var model: LineQualityModel

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                LineQualityView(model: model)
                    .padding(24)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}
