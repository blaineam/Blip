import SwiftUI
import MillerKit

// Settings, reached from the gear in the Overview corner — the nav-stack pattern the rest of
// the portfolio uses instead of burning a tab on it. Support/about/rating rows come from
// MillerKit, same as every other app in the suite; only the Blip-specific knobs live here.

struct SettingsScreen: View {
    @AppStorage("mobile.speed.server") private var speedServer = ""
    @AppStorage("mobile.ping.target") private var pingTarget = ""
    @AppStorage("mobile.trace.target") private var traceTarget = ""
    @StateObject private var geo = GeoIPDatabase.shared
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        Form {
            Section {
                TextField("192.168.1.50:3000", text: $speedServer)
                    .accessibilityIdentifier("settings.speedServer")
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Speed Test Server")
            } footer: {
                Text("A self-hosted OpenSpeedTest server (Docker) or compatible endpoint. The Speed tab's source menu switches between this and the public OpenSpeedTest service — same rule as Blip for Mac: open-source endpoints only, nothing reverse-engineered.")
            }

            Section {
                TextField("Ping target — 1.1.1.1", text: $pingTarget)
                    .accessibilityIdentifier("settings.pingTarget")
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Traceroute target — 1.1.1.1", text: $traceTarget)
                    .accessibilityIdentifier("settings.traceTarget")
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("Network Tools")
            } footer: {
                Text("Defaults to 1.1.1.1 when empty. Hostnames or IPv4 addresses.")
            }

            Section {
                NavigationLink { ProSheet(onDone: nil) } label: {
                    HStack { Label("Blip Pro", systemImage: "sparkles"); Spacer(); if !pro.isPro { ProBadge() } }
                }
                .accessibilityIdentifier("settings.pro")
            } footer: {
                Text("Optional one-time purchase. The free app is the basic monitor and Blip Bench, with 2 speed tests a day. Blip Pro unlocks the rest: more speed tests, the Cable Speed Test, traceroute and the map, external volumes, exports, and Shortcuts. It funds new features and the fixes each new device and iOS release needs.")
            }

            Section {
                if MobilePro.allows(.traceroute) {
                    geoRow
                } else {
                    Button { MobilePro.showSheet() } label: {
                        HStack { ProBadge(); Text("Traceroute and hop locations are part of Blip Pro"); Spacer() }
                    }
                    .accessibilityIdentifier("settings.geoip.locked")
                    // Free people who installed the database earlier can still reclaim the space.
                    if case .ready = geo.status {
                        Button(role: .destructive) { geo.remove() } label: {
                            Label("Remove Database", systemImage: "trash")
                        }
                        .accessibilityIdentifier("settings.geoip.remove")
                    }
                }
            } header: {
                Text("Hop Locations")
            } footer: {
                Text("A free offline IP-location database (DB-IP Lite) that annotates traceroute hops with city and country. Around 100 MB; downloaded once, updated monthly if you leave it installed. Lookups never leave the device.")
            }

            SupportSection(app: .blip, extraContext: ["platform": "iOS"])
            LoveThisAppSection(app: .blip)
            AboutSection(app: .blip)

            Section {
                Text("Everything Blip shows on iOS is what the system honestly exposes to a well-behaved app — no private APIs, no permission grabs. The Mac app's deeper powers (fans, SMART, other apps' processes) have no sandbox-legal iOS equivalent, so they aren't faked here.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("settings.form")
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { geo.loadIfPresent() }
    }

    @ViewBuilder
    private var geoRow: some View {
        switch geo.status {
        case .absent:
            Button { geo.download() } label: {
                Label("Download GeoIP Database", systemImage: "arrow.down.circle")
            }
            .accessibilityIdentifier("settings.geoip.download")
        case .downloading(let p):
            HStack {
                if p >= 0 { ProgressView(value: p) } else { ProgressView() }
                Button("Cancel") { geo.cancelDownload() }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("settings.geoip.cancel")
            }
        case .ready(let date, let type):
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text("Installed — \(type)").accessibilityIdentifier("settings.geoip.status")
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .foregroundStyle(.green)
                Text("Updated \(date.formatted(date: .abbreviated, time: .omitted)) · \(GeoIPDatabase.attribution)")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings.geoip.updated")
            }
            Button(role: .destructive) { geo.remove() } label: {
                Label("Remove Database", systemImage: "trash")
            }
            .accessibilityIdentifier("settings.geoip.remove")
        case .failed(let why):
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(why).accessibilityIdentifier("settings.geoip.status")
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.footnote).foregroundStyle(.orange)
                Button { geo.download() } label: { Label("Try Again", systemImage: "arrow.clockwise") }
                    .accessibilityIdentifier("settings.geoip.retry")
            }
        }
    }
}

enum NetworkTargets {
    static var ping: String {
        let v = UserDefaults.standard.string(forKey: "mobile.ping.target")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return v.isEmpty ? "1.1.1.1" : v
    }
    static var trace: String {
        let v = UserDefaults.standard.string(forKey: "mobile.trace.target")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return v.isEmpty ? "1.1.1.1" : v
    }
}
