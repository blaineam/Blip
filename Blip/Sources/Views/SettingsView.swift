import SwiftUI
import ServiceManagement
import MillerKit

struct SettingsView: View {
    @AppStorage("accentColorOverride") private var colorOverride: String = ""
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showMemory") private var showMemory = true
    @AppStorage("showDisk") private var showDisk = true
    @AppStorage("showNetworkDot") private var showNetworkDot = true
    @AppStorage("showGPU") private var showGPU = false
    @AppStorage("showMeasurementLabels") private var showMeasurementLabels = true
    @AppStorage("showValueLabels") private var showValueLabels = true
    @AppStorage("menuBarLayout") private var menuBarLayout: String = "horizontal"
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("pingTarget") private var pingTarget: String = "1.1.1.1"
    @AppStorage("tracerouteTarget") private var tracerouteTarget: String = ""
    @AppStorage("speedTestOpenSpeedTestURL") private var openSpeedTestURL: String = ""
    @AppStorage("colorizeUtilization") private var colorizeUtilization = true
    @AppStorage("showRecommendations") private var showRecommendations = true
    @AppStorage(DetailPanelStyle.key) private var detailStyle: DetailPanelStyle = .beside

    var helperClient: HelperClient?
    /// Used by the Recommendations "Reset" action; nil when Settings is opened without it.
    var monitor: SystemMonitor?

    /// Optional on-device geolocation database for the traceroute map.
    @ObservedObject private var geoDB = GeoIPDatabase.shared
    @AppStorage("geoipAutoUpdate") private var geoipAutoUpdate = false

    /// Settings opens on General (tag 0), the first tab — not Menu Bar.
    @State private var selectedTab: Int = 0
    @ObservedObject private var pro = ProStore.shared

    /// The Pro tab, and how a locked control elsewhere in the app brings the user to it.
    static let proTab = 3
    static var pendingTab: Int?
    static let selectProTabNotification = Notification.Name("BLIP.settings.selectProTab")
    @State private var selectedMode: ColorMode = .category
    @State private var customColor: Color = .blue
    @State private var helperConnected = false
    @State private var helperInstalled = false
    @State private var helperVersion: String?
    @State private var helperOutdated = false

    enum ColorMode: String, CaseIterable {
        case category = "Category Colors"
        case monochrome = "Monochrome"
        case custom = "Custom Color"

        /// Shown in the picker. The raw values stay English (they're stable
        /// identifiers); Text(rawValue) would render them verbatim, so the
        /// display name goes through the string catalog here.
        var localizedTitle: String {
            switch self {
            case .category: return String(localized: "Category Colors", comment: "Menu bar color mode option")
            case .monochrome: return String(localized: "Monochrome", comment: "Menu bar color mode option")
            case .custom: return String(localized: "Custom Color", comment: "Menu bar color mode option")
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gear")
                }
                .tag(0)

            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }
                .tag(1)

            menuBarTab
                .tabItem {
                    Label("Menu Bar", systemImage: "menubar.rectangle")
                }
                .tag(2)

            ProSheet(onDone: nil)
                .tabItem {
                    Label("Pro", systemImage: "sparkles")
                }
                .tag(Self.proTab)
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.selectProTabNotification)) { _ in
            selectedTab = Self.proTab
        }
        .frame(minWidth: 440, idealWidth: 460, maxWidth: .infinity,
               minHeight: 320, idealHeight: 360, maxHeight: .infinity)
        .onAppear {
            if let tab = Self.pendingTab { selectedTab = tab; Self.pendingTab = nil }
            #if DEBUG
            if UITestMode.value("UITestSettingsTab") == "pro" { selectedTab = Self.proTab }
            #endif
            if !pro.allows(.customColors) {
                // Monochrome and custom are Blip Pro: a saved value is ignored (category colours).
                selectedMode = .category
            } else if colorOverride == "MENU_BAR" {
                selectedMode = .monochrome
            } else if colorOverride.isEmpty {
                selectedMode = .category
            } else {
                selectedMode = .custom
                if let c = Color(hex: colorOverride) {
                    customColor = c
                }
            }
            refreshHelperStatus()
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            refreshHelperStatus()
        }
    }

    private var generalTab: some View {
        Form {
            Toggle("Launch at Login", isOn: $launchAtLogin)
                .accessibilityIdentifier("settings.launchAtLogin")
                .onChange(of: launchAtLogin) { _, newValue in
                    do {
                        if newValue {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        launchAtLogin = !newValue
                    }
                }

            KeepAwakeSettingsSection(keepAwake: KeepAwake.shared,
                                     extrasAvailable: keepAwakeExtrasAvailable(monitor),
                                     helperNeedsUpdate: keepAwakeHelperNeedsUpdate(monitor))

            Section("Network") {
                HStack {
                    Text("Ping Target")
                    Spacer()
                    TextField("1.1.1.1", text: $pingTarget)
                        .accessibilityIdentifier("settings.pingTarget")
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                HStack {
                    Text("Traceroute Target")
                    Spacer()
                    TextField(pingTarget.isEmpty ? "1.1.1.1" : pingTarget, text: $tracerouteTarget)
                        .accessibilityIdentifier("settings.traceTarget")
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .disableAutocorrection(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("OpenSpeedTest Server")
                        Spacer()
                        TextField("http://192.168.1.50:3000", text: $openSpeedTestURL)
                            .accessibilityIdentifier("settings.speedServer")
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .disableAutocorrection(true)
                    }
                    Text("The Network → Speed Test runs against this OpenSpeedTest server. Self-host one for free (no third parties, unlimited): `docker run --rm -p 3000:3000 openspeedtest/latest`, then enter its address (e.g. http://192.168.1.50:3000).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Link("Powered by OpenSpeedTest", destination: URL(string: "https://openspeedtest.com")!)
                        Text("·").foregroundStyle(.tertiary)
                        Link("How to self-host", destination: URL(string: "https://openspeedtest.com/selfhosted-speedtest")!)
                    }
                    .font(.caption)
                }
            }

            Section("Traceroute Map — Location Database") {
                if pro.allows(.traceroute) {
                    locationDatabaseControls
                } else {
                    HStack(spacing: 6) {
                        ProBadge()
                        Text("Traceroute and the map are part of Blip Pro.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("See Blip Pro") {
                            NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
                        }
                        .accessibilityIdentifier("settings.pro.open")
                    }
                }
            }

            Section("Recommendations") {
                Toggle("Show optimization suggestions", isOn: $showRecommendations)
                    .accessibilityIdentifier("settings.recommendations.toggle")
                Text("Dismissable tips at the top of the menu — high CPU, memory pressure, thermals, low disk, S.M.A.R.T. and battery health.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if monitor != nil {
                    HStack {
                        Text("Dismissed suggestions")
                        Spacer()
                        Button("Reset") { monitor?.resetDismissedRecommendations() }
                            .accessibilityIdentifier("settings.recommendations.reset")
                    }
                }
            }

            #if APPSTORE
            if helperClient != nil {
                Section("Blip Helper") {
                    LabeledContent("Status") {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(helperOutdated ? Color.orange
                                      : (helperConnected ? Color.green : Color.secondary.opacity(0.4)))
                                .frame(width: 7, height: 7)
                            Text(helperStatusText)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !helperConnected {
                        Text("Install Blip Helper for fan speeds, temperatures, GPU utilization, disk I/O, battery health, S.M.A.R.T. drive health, and process monitoring.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Link("Download Blip Helper", destination: URL(string: "https://github.com/blaineam/blip/releases/latest")!)
                            .font(.caption)
                    } else if helperOutdated {
                        Text("An update to Blip Helper is available (this app is v\(appVersion)). Update it to get the latest features and fixes.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Link("Update Blip Helper", destination: URL(string: "https://github.com/blaineam/blip/releases/latest")!)
                            .font(.caption)
                    }
                }
            }
            #endif

            Section {
                LabeledContent("Version") {
                    // MillerKit's AppVersion, which resolves the enclosing
                    // .app rather than whatever bundle the calling code
                    // happens to sit in — and has no "1.0.0" fallback to
                    // mistake for a real version.
                    Text(AppVersion.display())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .accessibilityIdentifier("settings.version")
                }
                LabeledContent("Website") {
                    Link("wemiller.com/apps/blip", destination: URL(string: "https://wemiller.com/apps/blip/")!)
                        .font(.system(size: 12))
                }
                LabeledContent("GitHub") {
                    Link("blaineam/blip", destination: URL(string: "https://github.com/blaineam/blip")!)
                        .font(.system(size: 12))
                }
            }

            // The support and feedback rows are right here, inline. There used
            // to be a further "Open Support in Its Own Window" button under
            // them, which just re-opened this same content in a second
            // container — a duplicate of what the user is already looking at.
            // Removed. (The popover still routes to the support window,
            // because a transient popover can't host this itself.)
            SupportSection(app: .blip)
            LoveThisAppSection(app: .blip)
        }
        // NO review ask here. Opening Settings is not a success path, and this
        // is the screen with the "Report an Issue" button on it — asking someone
        // who came to complain is exactly what _shared/docs §4.6 forbids. The
        // ask lives on the disk detail panel (DiskDetailPanel), where the
        // benchmark actually finishes; DiskSpeedTester records the significant
        // action into the same UserDefaults-backed counters.
        .formStyle(.grouped)
        .padding()
    }

    private var appearanceTab: some View {
        Form {
            Section("Menu Bar Colors") {
                Picker("Mode", selection: $selectedMode) {
                    ForEach(ColorMode.allCases, id: \.self) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("settings.colorMode")
                .onChange(of: selectedMode) { _, newMode in
                    // Monochrome and custom colours are Blip Pro; category colours stay free.
                    if newMode != .category, !pro.allows(.customColors) {
                        selectedMode = .category
                        NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
                        return
                    }
                    applyColorMode(newMode)
                }
                if !pro.allows(.customColors) {
                    HStack(spacing: 6) {
                        ProBadge()
                        Text("Monochrome and custom colors are part of Blip Pro.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if selectedMode == .custom {
                    ColorPicker("Pick a color", selection: $customColor, supportsOpacity: false)
                        .accessibilityIdentifier("settings.colorPicker")
                        .onChange(of: customColor) { _, newColor in
                            colorOverride = newColor.hexString
                        }
                }
            }

            Section {
                HStack(spacing: 8) {
                    Text("Preview:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    livePreview
                }
            }

            Section {
                switch selectedMode {
                case .category:
                    Text("Blue for CPU, green for memory, orange for disk.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .monochrome:
                    Text("All bars match the system menu bar icon color.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .custom:
                    Text("All bars use your chosen color.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Live Preview (mirrors actual menu bar layout)

    @ViewBuilder
    private var livePreview: some View {
        if menuBarLayout == "horizontal" {
            horizontalPreview
        } else {
            stackedPreview
        }
    }

    private var stackedPreview: some View {
        HStack(alignment: .center, spacing: 3) {
            if showMeasurementLabels {
                VStack(alignment: .trailing, spacing: 3) {
                    if showCPU { previewLabel("CPU") }
                    if showMemory { previewLabel("MEM") }
                    if showDisk { previewLabel(" HD") }
                    if showGPU { previewLabel("GPU") }
                }
            }

            VStack(spacing: 3) {
                if showCPU { previewTinyBar(fill: 0.45, color: resolvedPreviewColor(.blue)) }
                if showMemory { previewTinyBar(fill: 0.67, color: resolvedPreviewColor(.green)) }
                if showDisk { previewTinyBar(fill: 0.34, color: resolvedPreviewColor(.orange)) }
                if showGPU { previewTinyBar(fill: 0.12, color: resolvedPreviewColor(.purple)) }
            }

            if showValueLabels {
                VStack(alignment: .trailing, spacing: 3) {
                    if showCPU { previewValue("45") }
                    if showMemory { previewValue("67") }
                    if showDisk { previewValue("34") }
                    if showGPU { previewValue("12") }
                }
            }

            if showNetworkDot {
                Circle()
                    .fill(resolvedPreviewColor(.green))
                    .frame(width: 4, height: 4)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private var horizontalPreview: some View {
        HStack(spacing: 8) {
            if showCPU { horizontalPreviewItem(label: "CPU", fill: 0.45, color: resolvedPreviewColor(.blue)) }
            if showMemory { horizontalPreviewItem(label: "MEM", fill: 0.67, color: resolvedPreviewColor(.green)) }
            if showDisk { horizontalPreviewItem(label: "HD", fill: 0.34, color: resolvedPreviewColor(.orange)) }
            if showGPU { horizontalPreviewItem(label: "GPU", fill: 0.12, color: resolvedPreviewColor(.purple)) }
            if showNetworkDot {
                Circle()
                    .fill(resolvedPreviewColor(.green))
                    .frame(width: 4, height: 4)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private func horizontalPreviewItem(label: String, fill: Double, color: Color) -> some View {
        HStack(spacing: 3) {
            if showMeasurementLabels {
                Text(label)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color.opacity(0.25))
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color)
                    .frame(width: 28 * fill)
            }
            .frame(width: 28, height: 3)
            if showValueLabels {
                Text(String(format: "%2.0f", fill * 100))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .frame(width: 18, alignment: .trailing)
            }
        }
    }

    private func previewTinyBar(fill: Double, color: Color) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color.opacity(0.25))
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 20 * fill)
        }
        .frame(width: 20, height: 3)
    }

    private func previewLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 6, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(height: 3)
    }

    private func previewValue(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 7, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(height: 3)
    }

    private func resolvedPreviewColor(_ fallback: Color) -> Color {
        switch selectedMode {
        case .category: return fallback
        case .monochrome: return .primary
        case .custom: return customColor
        }
    }

    private var appVersion: String {
        AppVersion.short()
    }

    private var helperStatusText: String {
        if helperConnected {
            let v = helperVersion.map { " · v\($0)" } ?? ""
            return helperOutdated ? String(localized: "Update available") + v : String(localized: "Connected") + v
        }
        return helperInstalled ? String(localized: "Not Running") : String(localized: "Not Installed")
    }

    /// The connected helper is outdated if it reports no version (a pre-versioning
    /// build) or a version older than this app, compared numerically (1.4.7 < 1.5.0).
    private func computeHelperOutdated(installedVersion: String?, connected: Bool) -> Bool {
        HelperVersionGate.isOutdated(installed: installedVersion, app: appVersion, connected: connected)
    }

    private func refreshHelperStatus() {
        guard let helperClient else { return }
        helperConnected = helperClient.isConnected
        helperInstalled = helperClient.isHelperInstalled
        let version = helperClient.latestSnapshot?.helperVersion
        helperVersion = version
        helperOutdated = computeHelperOutdated(installedVersion: version, connected: helperClient.isConnected)
    }

    private func applyColorMode(_ mode: ColorMode) {
        switch mode {
        case .category:
            colorOverride = ""
        case .monochrome:
            colorOverride = "MENU_BAR"
        case .custom:
            colorOverride = customColor.hexString
        }
    }

    private var menuBarTab: some View {
        Form {
            Section("Visible Items") {
                Toggle("CPU", isOn: $showCPU).accessibilityIdentifier("settings.menubar.showCPU")
                Toggle("Memory", isOn: $showMemory).accessibilityIdentifier("settings.menubar.showMemory")
                Toggle("Disk", isOn: $showDisk).accessibilityIdentifier("settings.menubar.showDisk")
                Toggle("GPU", isOn: $showGPU).accessibilityIdentifier("settings.menubar.showGPU")
                Toggle("Network Indicator", isOn: $showNetworkDot).accessibilityIdentifier("settings.menubar.showNetworkDot")
            }
            Section("Layout") {
                Picker("Menu Bar Style", selection: $menuBarLayout) {
                    Text("Stacked (compact)").tag("stacked")
                    Text("Horizontal (wide)").tag("horizontal")
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("settings.menubar.layout")
                Picker("Details", selection: $detailStyle) {
                    Text("Beside the menu, on hover").tag(DetailPanelStyle.beside)
                    Text("Inside the menu, on click").tag(DetailPanelStyle.inline)
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("settings.menubar.detailStyle")
            }
            Section("Display") {
                Toggle("Show Measurement Labels", isOn: $showMeasurementLabels)
                Toggle("Show Value Labels", isOn: $showValueLabels)
                Toggle("Colorize at high utilization", isOn: $colorizeUtilization)
            }

            Section {
                HStack(spacing: 8) {
                    Text("Preview:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    livePreview
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Location database controls

    private static let dbDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMM yyyy"; return f
    }()

    @ViewBuilder
    private var locationDatabaseControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch geoDB.status {
            case .absent:
                HStack {
                    Image(systemName: "globe").foregroundStyle(.secondary)
                    Text("Not installed").foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.geoip.status")
                    Spacer()
                    Button("Download") { geoDB.download() }
                        .accessibilityIdentifier("settings.geoip.download")
                }
            case .downloading(let p):
                HStack(spacing: 8) {
                    if p < 0 {
                        ProgressView().controlSize(.small)
                        Text("Downloading…").font(.caption).foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.geoip.status")
                    } else {
                        ProgressView(value: p).frame(width: 130)
                        Text("Downloading… \(Int(p * 100))%").font(.caption).foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.geoip.status")
                    }
                    Spacer()
                    Button("Cancel") { geoDB.cancelDownload() }
                        .accessibilityIdentifier("settings.geoip.cancel")
                }
            case .ready(let date, let type):
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Installed — \(type), \(Self.dbDateFormatter.string(from: date))")
                        .accessibilityIdentifier("settings.geoip.status")
                    Spacer()
                    Button("Update") { geoDB.download() }
                        .accessibilityIdentifier("settings.geoip.update")
                    Button("Remove", role: .destructive) { geoDB.remove() }
                        .accessibilityIdentifier("settings.geoip.remove")
                }
            case .failed(let msg):
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.geoip.status")
                    Spacer()
                    Button("Retry") { geoDB.download() }
                        .accessibilityIdentifier("settings.geoip.retry")
                }
            }

            Toggle("Keep it up to date automatically", isOn: $geoipAutoUpdate)
                .onChange(of: geoipAutoUpdate) { _, on in
                    if on { geoDB.runAutoUpdateCheck(force: true) }
                }
                .disabled(!geoDB.isReady)
            Text(geoDB.isReady
                 ? "Checks DB-IP about once a day and downloads a newer monthly release when one is available."
                 : "Download the database first to enable automatic updates.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("Optional. The traceroute map plots hops using this on-device database — no IP addresses are ever sent to a third-party geolocation service. About 130 MB; published monthly, so you can update it here whenever you like.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link(GeoIPDatabase.attribution, destination: GeoIPDatabase.attributionURL)
                .font(.caption)
        }
    }
}

// MARK: - Color to Hex

extension Color {
    var hexString: String {
        guard let components = NSColor(self).usingColorSpace(.sRGB) else { return "" }
        // Rounded, not truncated: 0x3A / 255 * 255 lands a hair under 58 in floating point,
        // so truncation turned every picked colour a shade darker on the round trip.
        let r = Int((components.redComponent * 255).rounded())
        let g = Int((components.greenComponent * 255).rounded())
        let b = Int((components.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }
}
