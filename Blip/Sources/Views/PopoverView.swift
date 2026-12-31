import SwiftUI
import MillerKit

/// Main popover content showing overview rows.
/// Hover triggers detail panel via a separate NSPanel managed by AppDelegate.
struct PopoverView: View {
    @ObservedObject var monitor: SystemMonitor
    @AppStorage("accentColorOverride") private var colorOverride: String = ""
    @AppStorage("showRecommendations") private var showRecommendations = true
    @AppStorage("popoverPinned") private var isPinned = false
    @AppStorage(DetailPanelStyle.key) private var detailStyle: DetailPanelStyle = .beside
    /// Inline mode: the one section whose details are expanded under its row.
    @State private var expanded: PopoverSection?
    @ObservedObject private var pro = ProStore.shared
    #if APPSTORE
    private var helperConnected: Bool { monitor.helperClient.isConnected }
    #endif

    /// Callback when a section is hovered — AppDelegate handles showing the detail window.
    var onHoverSection: ((PopoverSection?) -> Void)?
    @ObservedObject var benchEngine: BenchEngine
    /// For the footer's snapshot share — recent speed results enrich the export.
    var speedHistory: [NetSpeedResult] = []

    private var benchScoreLabel: String {
        if benchEngine.isRunning { return String(localized: "running…") }
        if let r = benchEngine.lastResult { return "\(Int(r.composite.rounded()))" }
        return String(localized: "run")
    }
    var onOpenSettings: (() -> Void)?
    /// Opens Settings (where the support rows live) via AppDelegate, which
    /// also closes this popover on the way.
    var onOpenSupport: (() -> Void)? = nil
    /// Pins / unpins the popover (AppDelegate owns its behavior).
    var onTogglePin: (() -> Void)? = nil
    /// Builds a section's detail panel for inline mode.
    var inlineDetail: ((PopoverSection) -> AnyView)? = nil

    var body: some View {
        VStack(spacing: 0) {
            overviewRow(.cpu)
            overviewRow(.memory)
            overviewRow(.disk)
            overviewRow(.network)
            #if APPSTORE
            if helperConnected {
                overviewRow(.gpu)
            }
            #else
            // GPU utilization is helper-only; hide it in screenshots so they
            // represent the base (no-helper) experience honestly.
            if !BlipScreenshotMode.isActive {
                overviewRow(.gpu)
            }
            #endif
            overviewRow(.thermal)
            overviewRow(.bench)

            if monitor.snapshot.battery.isPresent {
                overviewRow(.battery)
            }
            overviewRow(.awake)

            Divider()
                .padding(.vertical, 4)

            // System info footer
            VStack(spacing: 3) {
                // The plans button sits beside the system lines, which are about its height, so the
                // panel does not grow for it. A build that sells nothing draws nothing there.
                HStack(spacing: 0) {
                    VStack(spacing: 3) {
                        if !monitor.snapshot.system.macModel.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "laptopcomputer")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                Text(monitor.snapshot.system.macModel)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .accessibilityIdentifier("popover.footer.model")
                                Spacer()
                            }
                            .padding(.horizontal, 8)

                            HStack(spacing: 6) {
                                Image(systemName: "apple.logo")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                Text(monitor.snapshot.system.macOSVersion)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityIdentifier("popover.footer.os")
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                        }

                        HStack(spacing: 12) {
                            HStack(spacing: 3) {
                                Image(systemName: "clock")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                Text(Fmt.uptime(monitor.snapshot.system.uptime))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .accessibilityIdentifier("popover.footer.uptime")
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                    }
                    PlansButton()
                        .padding(.trailing, 8)
                }

                // Support row: opens Settings, which is where the support and
                // feedback rows live. It can't be a sheet — this popover is
                // .transient and takes the sheet down with it — but the answer
                // to that was never a second top-level window. Blip is an
                // LSUIElement app, and a SwiftUI `Window` scene there isn't
                // created on demand: it materialises at launch and sits in the
                // window list for the app's lifetime.
                Button {
                    onOpenSupport?()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "lifepreserver")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Text("Support & Feedback")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("popover.support")
                .padding(.horizontal, 8)

                HStack {
                    Text("Blip v\(AppVersion.short()) · \(String(format: "%.1f", monitor.snapshot.system.blipMemoryMB)) MB")
                        .font(.system(size: 8))
                        .foregroundStyle(.quaternary)
                        .accessibilityIdentifier("popover.footer.version")
                    Spacer()
                    // iOS-parity: one click hands you a Markdown snapshot of everything
                    // Blip knows right now (same file the iOS toolbar button produces).
                    if pro.allows(.historyExport) {
                        MacShareButton(makeItems: {
                            [MacSnapshotExport.file(monitor.snapshot, speedHistory: speedHistory)]
                        }, help: String(localized: "Share a snapshot of all stats as one file"))
                        .frame(width: 16, height: 14)
                        .accessibilityIdentifier("popover.share")
                    } else {
                        // The snapshot file is Blip Pro (the single-result cards in the panels stay free).
                        Button {
                            NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .frame(width: 16, height: 14)
                        .help("Share a snapshot of all stats: part of Blip Pro")
                        .accessibilityIdentifier("popover.share")
                    }

                    if onTogglePin != nil {
                        Button {
                            onTogglePin?()
                        } label: {
                            Image(systemName: isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10))
                                .foregroundStyle(isPinned ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        }
                        .buttonStyle(.plain)
                        .help(isPinned ? "Unpin — close when clicking elsewhere" : "Pin open — stays up, and can be dragged off into its own window")
                        .accessibilityIdentifier(isPinned ? "popover.pin.on" : "popover.pin.off")
                    }

                    Button {
                        onOpenSettings?()
                    } label: {
                        Image(systemName: "gear")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("popover.settings")

                    Button {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("popover.quit")
                }
                .padding(.horizontal, 8)
            }
            .padding(.bottom, 6)

            // Optimization suggestion at the BOTTOM: the popover is anchored at the top
            // and grows downward, so the banner's changing height never shifts the
            // hover rows above it. (Toggle in Settings.)
            if showRecommendations, let rec = monitor.recommendations.first {
                Divider().padding(.vertical, 2)
                recommendationBanner(rec)
                    .padding(.bottom, 6)
            }
        }
        .frame(width: 260)
        // No material of its own: NSPopover paints `.popover` across its whole frame, arrow
        // included, and AppDelegate keeps that one layer active (see unifyPopoverMaterial).
        // Stacking a second material here darkened the content against the arrow and the
        // frame's inset, which drew a lighter band across the top of the popover.
        .onAppear {
            if let section = BlipScreenshotMode.expandedSection { expanded = section }
        }
    }

    @ViewBuilder
    private func overviewRow(_ section: PopoverSection) -> some View {
        Group {
            switch section {
            case .cpu:
                OverviewRow(
                    icon: "cpu",
                    label: "CPU",
                    value: Fmt.percent(monitor.snapshot.cpu.totalUsage),
                    percent: monitor.snapshot.cpu.totalUsage,
                    color: .blue,
                    id: "cpu"
                )
            case .memory:
                OverviewRow(
                    icon: "memorychip",
                    label: "Memory",
                    value: Fmt.percent(monitor.snapshot.memory.usagePercent),
                    percent: monitor.snapshot.memory.usagePercent,
                    color: .green,
                    id: "memory"
                )
            case .disk:
                OverviewRow(
                    icon: "internaldrive",
                    label: "Disk",
                    value: Fmt.percent(monitor.snapshot.disk.primaryUsagePercent),
                    percent: monitor.snapshot.disk.primaryUsagePercent,
                    color: .orange,
                    id: "disk"
                )
            case .network:
                HStack(spacing: 8) {
                    Image(systemName: monitor.snapshot.network.isConnected ? "wifi" : "wifi.slash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.cyan)
                        .frame(width: 16)
                    Text("Network")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 60, alignment: .leading)
                        .accessibilityIdentifier("popover.row.network")
                    // Occupy same space as UsageBar(60) + value(40) = 108 with spacing
                    HStack(spacing: 4) {
                        HStack(spacing: 1) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 7))
                                .foregroundStyle(.green)
                            Text(Fmt.shortSpeed(monitor.snapshot.network.downloadSpeed))
                                .font(.system(size: 9, design: .monospaced))
                                .accessibilityIdentifier("popover.row.network.down")
                        }
                        HStack(spacing: 1) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 7))
                                .foregroundStyle(.blue)
                            Text(Fmt.shortSpeed(monitor.snapshot.network.uploadSpeed))
                                .font(.system(size: 9, design: .monospaced))
                                .accessibilityIdentifier("popover.row.network.up")
                        }
                    }
                    .frame(width: 108, alignment: .leading)
                    RowChevron()
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
            case .gpu:
                OverviewRow(
                    icon: "rectangle.3.group",
                    label: "GPU",
                    value: Fmt.percent(monitor.snapshot.gpu.utilization),
                    percent: monitor.snapshot.gpu.utilization,
                    color: .purple,
                    id: "gpu"
                )
            case .bench:
                OverviewRow(
                    icon: "gauge.with.needle",
                    label: "Bench",
                    value: benchScoreLabel,
                    percent: 0,
                    color: .purple,
                    id: "bench"
                )
            case .thermal:
                HStack(spacing: 8) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(thermalColor)
                        .frame(width: 16)
                    Text("Thermal")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 60, alignment: .leading)
                        .accessibilityIdentifier("popover.row.thermal")
                    Text(monitor.snapshot.system.thermalLevel.localizedName)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(thermalColor)
                        .frame(width: 108, alignment: .leading)
                        .accessibilityIdentifier("popover.row.thermal.value")
                    RowChevron()
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
            case .battery:
                OverviewRow(
                    icon: "battery.75",
                    label: "Battery",
                    value: Fmt.percent(monitor.snapshot.battery.level),
                    percent: monitor.snapshot.battery.level,
                    color: .green,
                    id: "battery"
                )
            case .awake:
                KeepAwakeOverviewRow(keepAwake: KeepAwake.shared)
            }
        }
        .environment(\.rowExpanded, detailStyle == .inline && expanded == section)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(expanded == section ? Color.primary.opacity(0.07) : Color.clear)
        )
        .padding(.horizontal, Self.inlineInset)
        .onHover { hovering in
            onHoverSection?(hovering ? section : nil)
        }
        .simultaneousGesture(TapGesture().onEnded {
            guard detailStyle == .inline, inlineDetail != nil else { return }
            withAnimation(.easeInOut(duration: 0.18)) {
                expanded = expanded == section ? nil : section
            }
        })

        if detailStyle == .inline, expanded == section, let inlineDetail {
            // Same inset and radius as the highlighted row above, so the two
            // read as one card.
            inlineDetail(section)
                .frame(width: 260 - 2 * Self.inlineInset)
                .modifier(ScrollIfNeeded(maxHeight: inlineMaxHeight))
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                .padding(.top, 2)
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private static let inlineInset: CGFloat = 6

    /// Tall panels (Network, Disk) scroll inside the popover rather than
    /// pushing it off the screen.
    private var inlineMaxHeight: CGFloat {
        max(260, (NSScreen.main?.visibleFrame.height ?? 800) - 420)
    }

    // MARK: - Recommendation banner

    @ViewBuilder
    private func recommendationBanner(_ rec: Recommendation) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: rec.icon)
                .font(.system(size: 12))
                .foregroundStyle(recColor(rec.severity))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("Suggestion")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(recColor(rec.severity))
                        .textCase(.uppercase)
                    if monitor.recommendations.count > 1 {
                        Text("· +\(monitor.recommendations.count - 1) more")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(rec.title)
                    .font(.system(size: 11, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("popover.recommendation.title")
                Text(rec.detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button {
                monitor.dismissRecommendation(rec.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityIdentifier("popover.recommendation.dismiss")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(recColor(rec.severity).opacity(0.12))
        )
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }

    private func recColor(_ s: Recommendation.Severity) -> Color {
        switch s {
        case .info: return .blue
        case .warning: return .orange
        case .critical: return .red
        }
    }

    private var thermalColor: Color {
        switch monitor.snapshot.system.thermalLevel {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }
}

// MARK: - Section Enum (shared with AppDelegate)

enum PopoverSection: String, CaseIterable {
    case cpu, memory, disk, network, gpu, thermal, battery, bench, awake
}
