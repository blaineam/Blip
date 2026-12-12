import SwiftUI

/// Menu bar view supporting stacked (compact) and horizontal (wide) layouts.
struct StatusItemView: View {
    @ObservedObject var monitor: SystemMonitor
    @AppStorage("accentColorOverride") private var colorOverride: String = ""
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showMemory") private var showMemory = true
    @AppStorage("showDisk") private var showDisk = true
    @AppStorage("showNetworkDot") private var showNetworkDot = true
    @AppStorage("showGPU") private var showGPU = false
    @AppStorage("showMeasurementLabels") private var showMeasurementLabels = true
    @AppStorage("showValueLabels") private var showValueLabels = true
    @AppStorage("menuBarLayout") private var menuBarLayout: String = "horizontal"
    @AppStorage("colorizeUtilization") private var colorizeUtilization = true
    @ObservedObject private var keepAwake = KeepAwake.shared
    @ObservedObject private var pro = ProStore.shared
    @AppStorage(KeepAwake.Keys.menuBarIndicator) private var showKeepAwakeIndicator = true

    var body: some View {
        Group {
            if menuBarLayout == "horizontal" {
                horizontalLayout
            } else {
                stackedLayout
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 22)
        .fixedSize()
    }

    /// GPU utilization is helper-only in the App Store build (the in-process
    /// GPUMonitor can't read it there), so mirror the popover: hide the row
    /// until the helper connects. The direct-download build always has it.
    private var showGPURow: Bool {
        #if APPSTORE
        return showGPU && monitor.helperClient.isConnected
        #else
        return showGPU
        #endif
    }

    // MARK: - Stacked Layout (compact vertical bars)

    private var stackedLayout: some View {
        HStack(alignment: .center, spacing: 3) {
            if showMeasurementLabels {
                VStack(alignment: .trailing, spacing: 2) {
                    if showCPU { stackedLabel("CPU", value: monitor.snapshot.cpu.totalUsage, color: .blue) }
                    if showMemory { stackedLabel("MEM", value: monitor.snapshot.memory.usagePercent, color: .green) }
                    if showDisk { stackedLabel(" HD", value: monitor.snapshot.disk.primaryUsagePercent, color: .orange) }
                    if showGPURow { stackedLabel("GPU", value: monitor.snapshot.gpu.utilization, color: .purple) }
                }
            }

            VStack(spacing: 3) {
                if showCPU { tinyBar(value: monitor.snapshot.cpu.totalUsage, color: .blue) }
                if showMemory { tinyBar(value: monitor.snapshot.memory.usagePercent, color: .green) }
                if showDisk { tinyBar(value: monitor.snapshot.disk.primaryUsagePercent, color: .orange) }
                if showGPURow { tinyBar(value: monitor.snapshot.gpu.utilization, color: .purple) }
            }

            if showValueLabels {
                VStack(alignment: .trailing, spacing: 2) {
                    if showCPU { tinyPercent(monitor.snapshot.cpu.totalUsage, color: .blue) }
                    if showMemory { tinyPercent(monitor.snapshot.memory.usagePercent, color: .green) }
                    if showDisk { tinyPercent(monitor.snapshot.disk.primaryUsagePercent, color: .orange) }
                    if showGPURow { tinyPercent(monitor.snapshot.gpu.utilization, color: .purple) }
                }
            }

            networkDot
            keepAwakeIndicator
        }
    }

    // MARK: - Horizontal Layout (wide, side-by-side)

    private var horizontalLayout: some View {
        HStack(spacing: 8) {
            if showCPU { horizontalItem(label: "CPU", value: monitor.snapshot.cpu.totalUsage, color: .blue) }
            if showMemory { horizontalItem(label: "MEM", value: monitor.snapshot.memory.usagePercent, color: .green) }
            if showDisk { horizontalItem(label: "HD", value: monitor.snapshot.disk.primaryUsagePercent, color: .orange) }
            if showGPURow { horizontalItem(label: "GPU", value: monitor.snapshot.gpu.utilization, color: .purple) }
            networkDot
            keepAwakeIndicator
        }
    }

    private func horizontalItem(label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 3) {
            if showMeasurementLabels {
                Text(label)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(barColor(value, base: color))
            }

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(resolvedColor(color).opacity(0.25))
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(barColor(value, base: color))
                    .frame(width: 28 * min(value / 100, 1))
            }
            .frame(width: 28, height: 4)

            if showValueLabels {
                Text(String(format: "%2.0f", value))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .frame(width: 18, alignment: .trailing)
            }
        }
    }

    // MARK: - Shared Components

    @ViewBuilder
    private var networkDot: some View {
        if showNetworkDot && monitor.snapshot.network.isConnected {
            Circle()
                .fill(resolvedColor(.green))
                .frame(width: 4, height: 4)
        }
    }

    /// A Mac that won't sleep should say so where the user looks.
    @ViewBuilder
    private var keepAwakeIndicator: some View {
        if keepAwake.isActive && showKeepAwakeIndicator && pro.allows(.keepAwake) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 9))
                .foregroundStyle(resolvedColor(.orange))
        }
    }

    private func tinyBar(value: Double, color: Color) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(resolvedColor(color).opacity(0.25))
            RoundedRectangle(cornerRadius: 1.5)
                .fill(barColor(value, base: color))
                .frame(width: 20 * min(value / 100, 1))
        }
        .frame(width: 20, height: 3)
    }

    private func stackedLabel(_ text: String, value: Double, color: Color) -> some View {
        Text(text)
            .font(.system(size: 6, weight: .semibold, design: .monospaced))
            .foregroundStyle(barColor(value, base: color))
            .frame(height: 5)
    }

    private func tinyPercent(_ value: Double, color: Color) -> some View {
        Text(String(format: "%2.0f", value))
            .font(.system(size: 7, weight: .medium, design: .monospaced))
            .foregroundStyle(barColor(value, base: color))
            .frame(height: 5)
    }

    private func barColor(_ value: Double, base: Color) -> Color {
        guard colorizeUtilization else { return resolvedColor(base) }
        if value > 90 { return .red }
        if value > 70 { return .orange }
        return resolvedColor(base)
    }

    private func resolvedColor(_ fallback: Color) -> Color {
        // Monochrome and custom colours are Blip Pro; a saved value falls back to category
        // colours while locked.
        let override = pro.allows(.customColors) ? colorOverride : ""
        if override == "MENU_BAR" {
            return .primary
        }
        guard !override.isEmpty else { return fallback }
        return Color(hex: override) ?? fallback
    }
}

// MARK: - Color Hex Extension

extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6 else { return nil }
        var rgb: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&rgb) else { return nil }
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}
