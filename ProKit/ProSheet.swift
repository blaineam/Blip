//
//  ProSheet.swift
//  Blip
//
//  The one place Blip asks for money. iPhone and iPad show the graphic plans screen (Paywall/),
//  the Mac App Store build opens it from the Settings tab, and the direct download lists what Pro
//  adds and takes a license key. Also the one-time sheet for people who were using something that is
//  now Pro. Used by the Mac settings window and the iOS app.
//

import SwiftUI

struct ProSheet: View {
    var onDone: (() -> Void)?
    @ObservedObject private var store = ProStore.shared
    @State private var licenceText = ""
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        #if os(iOS)
        // The graphic plans screen, closed by its own button.
        BlipPlansView()
            .toolbar(.hidden, for: .navigationBar)
        #elseif APPSTORE
        summary
        #else
        directDownload
        #endif
    }

    #if os(macOS) && APPSTORE
    /// Set by a locked control before Settings opens, so the plans open with the tab.
    static var plansRequested = false
    @State private var showsPlans = false

    /// The Settings tab: the state, and the door to the plans screen, which needs more room than
    /// this window has.
    private var summary: some View {
        ZStack {
            ProBackdrop(reduceMotion: reduceMotion)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    if store.isPro {
                        Label("Blip Pro is unlocked", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(ProPalette.green)
                            .accessibilityIdentifier("ProUnlocked")
                    }
                    if store.source == .license {
                        Button("Remove license key") { Task { await store.removeLicence() } }
                            .buttonStyle(.plain)
                            .font(.footnote)
                            .accessibilityIdentifier("ProLicenceRemove")
                    }
                    Button { showsPlans = true } label: { ctaLabel(Text("See Blip Pro and plans")) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ProPlansButton")
                    Button("Restore Purchase") { Task { await store.restore() } }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .disabled(store.isWorking)
                        .accessibilityIdentifier("ProRestoreButton")
                    if let message = store.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text(ProSheet.supportNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("ProSupportNote")
                    if let onDone {
                        Button("Done", action: onDone)
                            .accessibilityIdentifier("ProDoneButton")
                    }
                }
                .padding(22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .task { await store.refresh() }
        .sheet(isPresented: $showsPlans) { BlipPlansView() }
        .onAppear { openRequestedPlans() }
        .onReceive(NotificationCenter.default.publisher(for: ProAccess.showSheetNotification)) { _ in openRequestedPlans() }
    }

    private func openRequestedPlans() {
        if ProSheet.plansRequested { showsPlans = true; ProSheet.plansRequested = false }
    }
    #endif

    #if os(macOS) && !APPSTORE
    private var directDownload: some View {
        ZStack {
            ProBackdrop(reduceMotion: reduceMotion)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    ProPreviewDeck(reduceMotion: reduceMotion)
                    featureGrid
                    footnotes
                    if store.isPro || store.isFreeOnlyBuild || store.message != nil { status }
                }
                .padding(.horizontal, 22)
                .padding(.top, 26)
                .padding(.bottom, 24)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { ctaBar }
        .task { await store.refresh() }
    }
    #endif

    // iPhone and iPad show BlipPlansView instead of everything below.
    #if os(macOS)
    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.headline)
                    .foregroundStyle(ProPalette.blue)
                Text("Optional")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            Text("Blip Pro")
                .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                .foregroundStyle(ProPalette.heroGradient)
                .accessibilityIdentifier("ProTitle")
            Text("Blip is free for the basics. Pro unlocks everything else.")
                .font(.title3.weight(.medium))
                .foregroundStyle(.primary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    #if os(macOS) && !APPSTORE
    // MARK: Features

    private var featureGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 320 : 240), spacing: 12, alignment: .top)], spacing: 12) {
            ForEach(Array(ProFeatureCopy.rows.enumerated()), id: \.element.symbol) { i, r in
                ProFeatureCard(symbol: r.symbol, title: r.title, detail: r.detail, tint: ProPalette.tint(i))
            }
        }
    }

    private var footnotes: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.isFreeOnlyBuild {
                Label("One purchase, yours on every device signed in to your Apple Account. No subscription.", systemImage: "infinity")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(ProSheet.supportNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ProSupportNote")
        }
    }

    // MARK: State and the one call to action

    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.isPro {
                Label("Blip Pro is unlocked", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(ProPalette.green)
                    .accessibilityIdentifier("ProUnlocked")
            } else if store.isFreeOnlyBuild {
                // The direct download and Homebrew cask carry the free features only.
                Text("This download includes the free features. Blip Pro is part of the App Store version.")
                    .font(.footnote)
            }
            if store.source == .license {
                Button("Remove license key") { Task { await store.removeLicence() } }
                    .buttonStyle(.plain)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ProLicenceRemove")
            }
            if let message = store.message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var ctaBar: some View {
        if store.isPro && onDone == nil {
            EmptyView()
        } else {
            VStack(spacing: 8) {
                if !store.isPro {
                    if store.isFreeOnlyBuild {
                        Link(destination: ProBuild.appStoreURL) {
                            ctaLabel(Text("Get Blip Pro on the App Store"))
                        }
                        .accessibilityIdentifier("ProAppStoreLink")
                        licenceEntry
                    }
                }
                if let onDone {
                    Button("Done", action: onDone)
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ProDoneButton")
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider().opacity(0.5) }
        }
    }

    /// The Mac direct and Homebrew builds: a Miller Suite or Ultimate subscriber pastes the license key.
    @ViewBuilder private var licenceEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Miller Suite or Ultimate subscriber? Paste your Blip Pro license key to unlock it here.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("License key", text: $licenceText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("ProLicenceField")
                Button("Activate") { Task { await store.activateLicence(licenceText); if store.isPro { licenceText = "" } } }
                    .disabled(licenceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isWorking)
                    .accessibilityIdentifier("ProLicenceActivate")
            }
        }
    }

    #endif

    private func ctaLabel(_ text: Text) -> some View {
        text
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ProPalette.ctaGradient)
            )
            .shadow(color: ProPalette.blue.opacity(scheme == .dark ? 0.35 : 0.30), radius: 14, y: 6)
            .contentShape(Rectangle())
    }
    #endif

    static var supportNote: LocalizedStringKey {
        "Blip Pro is completely optional. Blip is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the app keeps working either way."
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

// The locked rows and the upgrade notice are Mac views.
#if os(macOS)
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
#endif

// MARK: - Design pieces

/// Blip's own colours: the blue/teal/indigo of its category monitors. No yellow, gold or amber.
enum ProPalette {
    static let blue = Color(red: 0.20, green: 0.52, blue: 1.0)
    static let teal = Color(red: 0.10, green: 0.74, blue: 0.78)
    static let indigo = Color(red: 0.42, green: 0.36, blue: 0.96)
    static let green = Color(red: 0.16, green: 0.72, blue: 0.46)
    static let pink = Color(red: 0.93, green: 0.32, blue: 0.58)
    static let heroGradient = LinearGradient(colors: [blue, indigo], startPoint: .leading, endPoint: .trailing)
    static let ctaColors = [Color(red: 0.16, green: 0.46, blue: 0.98), Color(red: 0.38, green: 0.34, blue: 0.94)]
    static let ctaGradient = LinearGradient(colors: ctaColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let tints = [teal, blue, indigo, pink, green, blue, teal, indigo]
    static func tint(_ i: Int) -> Color { tints[i % tints.count] }
}

#if os(macOS)
private struct ProBackdrop: View {
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.05, green: 0.06, blue: 0.10) : Color(red: 0.96, green: 0.97, blue: 1.0))
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                GeometryReader { g in
                    ZStack {
                        orb(ProPalette.blue, g.size.width * 0.9).offset(x: -g.size.width * 0.30 + CGFloat(sin(t / 7)) * 24, y: -g.size.height * 0.32)
                        orb(ProPalette.indigo, g.size.width * 0.8).offset(x: g.size.width * 0.32 + CGFloat(cos(t / 9)) * 24, y: -g.size.height * 0.10)
                        orb(ProPalette.teal, g.size.width * 0.7).offset(x: -g.size.width * 0.05, y: g.size.height * 0.40 + CGFloat(sin(t / 8)) * 18)
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
            }
            .opacity(scheme == .dark ? 0.55 : 0.42)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
    private func orb(_ c: Color, _ d: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [c.opacity(0.55), c.opacity(0)], center: .center, startRadius: 0, endRadius: d / 2)).frame(width: d, height: d)
    }
}

/// A feature as a card: tinted icon tile, title, one line.
private struct ProFeatureCard: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let tint: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(scheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.78)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.07)))
        .accessibilityElement(children: .combine)
    }
}

/// Live previews of what Pro adds: the hop map, the live latency line, and the menu bar in
/// your own colours. Decorative, so hidden from accessibility; still when Reduce Motion is on.
private struct ProPreviewDeck: View {
    let reduceMotion: Bool
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { hopCard; VStack(spacing: 12) { latencyCard; menuBarCard } }.fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) { hopCard; latencyCard; menuBarCard }
        }
        .accessibilityHidden(true)
    }
    private var hopCard: some View { ProPreviewCard(title: "Traceroute and map") { HopMapPreview(reduceMotion: reduceMotion).frame(maxHeight: .infinity) }.frame(minWidth: 260, maxHeight: .infinity) }
    private var latencyCard: some View { ProPreviewCard(title: "Unlimited speed tests") { LatencyPreview(reduceMotion: reduceMotion) } }
    private var menuBarCard: some View { ProPreviewCard(title: "Colors") { MenuBarPreview(reduceMotion: reduceMotion) } }
}

private struct ProPreviewCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8).foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(scheme == .dark ? 0.12 : 0.07)))
        .shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.08), radius: 16, y: 8)
    }
}

/// Five hops with a pulse travelling along the path and per-hop latency under each.
private struct HopMapPreview: View {
    let reduceMotion: Bool
    private let ms = ["1", "8", "14", "23", "31"]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0.62 : (ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.2)) / 3.2
            VStack(spacing: 6) {
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    let pts: [CGPoint] = (0..<5).map { i in
                        CGPoint(x: 12 + (w - 24) * CGFloat(i) / 4, y: i % 2 == 0 ? h * 0.68 : h * 0.30)
                    }
                    ZStack {
                        Path { p in p.move(to: pts[0]); pts.dropFirst().forEach { p.addLine(to: $0) } }
                            .stroke(ProPalette.blue.opacity(0.35), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [1, 6]))
                        Path { p in p.move(to: pts[0]); pts.dropFirst().forEach { p.addLine(to: $0) } }
                            .trim(from: 0, to: t)
                            .stroke(ProPalette.heroGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        ForEach(0..<5, id: \.self) { i in
                            let reached = Double(i) / 4 <= t + 0.001
                            Circle().fill(reached ? ProPalette.blue : ProPalette.blue.opacity(0.25))
                                .frame(width: i == 4 ? 15 : 11, height: i == 4 ? 15 : 11)
                                .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1.5))
                                .position(pts[i])
                        }
                    }
                }
                .frame(minHeight: 74, maxHeight: .infinity)
                HStack {
                    ForEach(ms, id: \.self) { m in
                        Text("\(m) ms").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}

/// A live latency line drawing itself, with the number ticking beside it.
private struct LatencyPreview: View {
    let reduceMotion: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 3.0 : ctx.date.timeIntervalSinceReferenceDate * 0.9
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(Int(round(940 + 60 * sin(t))))")
                        .font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
                    Text("Mbps").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                GeometryReader { g in
                    let n = 40
                    let pts: [CGPoint] = (0..<n).map { i in
                        let x = g.size.width * CGFloat(i) / CGFloat(n - 1)
                        let v = 0.5 + 0.28 * sin(Double(i) / 3.2 + t) + 0.12 * sin(Double(i) / 1.3 + t * 1.7)
                        return CGPoint(x: x, y: g.size.height * (1 - CGFloat(v)))
                    }
                    ZStack {
                        Path { p in p.move(to: CGPoint(x: 0, y: g.size.height)); pts.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.closeSubpath() }
                            .fill(LinearGradient(colors: [ProPalette.teal.opacity(0.35), ProPalette.teal.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        Path { p in p.move(to: pts[0]); pts.dropFirst().forEach { p.addLine(to: $0) } }
                            .stroke(ProPalette.teal, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(height: 52)
            }
        }
    }
}

/// A menu bar strip that cycles between Blip's category colours, monochrome and a custom colour.
private struct MenuBarPreview: View {
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme
    private let looks: [(String, [Color])] = [
        ("Categories", [ProPalette.blue, ProPalette.green, ProPalette.pink, ProPalette.teal]),
        ("Monochrome", [Color.primary.opacity(0.85), Color.primary.opacity(0.85), Color.primary.opacity(0.85), Color.primary.opacity(0.85)]),
        ("Your color", [ProPalette.indigo, ProPalette.indigo, ProPalette.indigo, ProPalette.indigo]),
    ]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10, paused: reduceMotion)) { ctx in
            let idx = reduceMotion ? 0 : Int(ctx.date.timeIntervalSinceReferenceDate / 2.4) % looks.count
            let look = looks[idx]
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ForEach(Array(zip(["CPU 12%", "MEM 48%", "NET 3.1M", "DSK 61%"], look.1)), id: \.0) { label, c in
                        HStack(spacing: 5) {
                            Capsule().fill(c).frame(width: 4, height: 14)
                            Text(label).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(scheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.07)))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: idx)
                Text(look.0).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
