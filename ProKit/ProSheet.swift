//
//  ProSheet.swift
//  Blip
//
//  The one place Blip asks for money: what Pro adds, one price, restore, and a plain note
//  that it is optional. Also the one-time sheet for people who were using something that is
//  now Pro. Used by the Mac settings window and the iOS app.
//

import SwiftUI

struct ProSheet: View {
    var onDone: (() -> Void)?
    @ObservedObject private var store = ProStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Blip Pro")
                    .font(.largeTitle.bold())
                    .accessibilityIdentifier("ProTitle")
                Text("Blip is free for the basics. Pro unlocks everything else.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(ProFeatureCopy.rows, id: \.symbol) { r in row(r.symbol, r.title, r.detail) }
                }
                if !store.isFreeOnlyBuild {
                    Text("One purchase, yours on every device signed in to your Apple Account. No subscription.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text(ProSheet.supportNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ProSupportNote")
                if store.isPro {
                    Label("Blip Pro is unlocked", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("ProUnlocked")
                } else if store.isFreeOnlyBuild {
                    // The direct download and Homebrew cask carry the free features only.
                    Text("This download includes the free features. Blip Pro is part of the App Store version.")
                        .font(.footnote)
                    Link("Get Blip Pro on the App Store", destination: ProBuild.appStoreURL)
                        .font(.headline)
                        .accessibilityIdentifier("ProAppStoreLink")
                } else {
                    Button {
                        Task { await store.buy() }
                    } label: {
                        Text(buyTitle).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(store.isWorking || store.price == nil)
                    .accessibilityIdentifier("ProBuyButton")
                    Button("Restore Purchase") { Task { await store.restore() } }
                        .frame(maxWidth: .infinity)
                        .disabled(store.isWorking)
                        .accessibilityIdentifier("ProRestoreButton")
                }
                if let message = store.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                if let onDone {
                    Button("Done", action: onDone)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("ProDoneButton")
                }
            }
            .padding()
        }
        .task { await store.refresh() }
    }

    static var supportNote: LocalizedStringKey {
        "Blip Pro is completely optional. Blip is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way."
    }

    private var buyTitle: String {
        if let price = store.price { return String(localized: "Unlock Blip Pro for \(price)") }
        return String(localized: "Unlock Blip Pro")
    }

    private func row(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 34).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// What Pro adds, in the order the sheet shows it.
enum ProFeatureCopy {
    struct Row: @unchecked Sendable { let symbol: String; let title: LocalizedStringKey; let detail: LocalizedStringKey }
    /// Keep Awake exists on the Mac only.
    static var rows: [Row] {
        #if os(macOS)
        return all
        #else
        return all.filter { $0.symbol != "cup.and.saucer" }
        #endif
    }

    private static let all: [Row] = [
        Row(symbol: "cable.connector", title: "Cable Speed Test", detail: "Qualify an Ethernet run against any iperf3 server."),
        Row(symbol: "point.3.connected.trianglepath.dotted", title: "Traceroute and map", detail: "Live traceroute with per-hop loss and latency, and a hop map."),
        Row(symbol: "speedometer", title: "Unlimited speed tests", detail: "Free includes two speed tests a day. Pro has no limit, and can run them on a schedule."),
        Row(symbol: "cup.and.saucer", title: "Keep Awake", detail: "Keep your Mac awake, even with the lid closed."),
        Row(symbol: "internaldrive", title: "Drive health and external disks", detail: "SSD health, and monitoring and testing of external drives."),
        Row(symbol: "paintpalette", title: "Colors", detail: "Monochrome or your own menu bar color."),
        Row(symbol: "square.and.arrow.up", title: "History and export", detail: "Keep your full test history and export it."),
        Row(symbol: "wand.and.sparkles", title: "Shortcuts", detail: "Every Blip action in the Shortcuts app, and ending processes from the list."),
    ]
}

/// A small "Pro" capsule for locked controls.
struct ProBadge: View {
    var body: some View {
        Text("Pro")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("ProBadge")
    }
}

/// A compact "this is part of Blip Pro" row for the narrow detail panels. Tapping it opens
/// the Pro tab in Settings (the panels are transient and cannot host a sheet).
struct ProLockedRow: View {
    let text: LocalizedStringKey
    var body: some View {
        Button {
            NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
        } label: {
            HStack(spacing: 6) {
                ProBadge()
                Text(text).font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ProLockedRow")
    }
}

/// Shown once to someone who was using features that are now Pro: unlock, or turn them off
/// in one click. The caller supplies what was in use and what "turn off" means.
struct ProMigrationView: View {
    let features: [ProFeature]
    let onUnlock: () -> Void
    let onTurnOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Some of what you use is now part of Blip Pro")
                .font(.title2.bold())
                .accessibilityIdentifier("ProMigrationTitle")
            Text("Blip is free for the basics, and these features now need Blip Pro:")
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(features, id: \.rawValue) { f in
                    Label(ProMigrationCopy.name(f), systemImage: "lock.fill")
                        .font(.body)
                }
            }
            .accessibilityIdentifier("ProMigrationList")
            Text(ProSheet.supportNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Turn Off Pro Features", action: onTurnOff)
                    .accessibilityIdentifier("ProMigrationTurnOff")
                Spacer()
                Button(ProBuild.isFreeOnlyBuild ? "Get Blip Pro on the App Store" : "Unlock Blip Pro", action: onUnlock)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("ProMigrationUnlock")
            }
        }
        .padding(20)
        .frame(minWidth: 380)
    }
}

enum ProMigrationCopy {
    static func name(_ f: ProFeature) -> LocalizedStringKey {
        switch f {
        case .speedTests: return "Unlimited speed tests"
        case .scheduledTests: return "Scheduled tests"
        case .cableSpeedTest: return "Cable Speed Test"
        case .traceroute: return "Traceroute and map"
        case .keepAwake: return "Keep Awake"
        case .driveHealth: return "Drive health"
        case .externalDisks: return "External disks"
        case .customColors: return "Monochrome and custom colors"
        case .historyExport: return "History and export"
        case .automation: return "Shortcuts"
        case .processControl: return "Ending processes"
        }
    }
}
