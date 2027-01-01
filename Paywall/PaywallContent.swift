//
//  PaywallContent.swift
//  Blip
//
//  What Blip's plans screen shows. Buying stays in `BlipPaywallStore`. Every line must be true
//  to the gates that use `ProFeature`, so iPhone/iPad and Mac each list their own features:
//  Keep Awake, scheduled tests and menu bar colors exist on the Mac only, and in the Mac App
//  Store build traceroute, drive health, the closed lid and ending processes need Blip Helper.
//

#if APPSTORE || os(iOS)
import SwiftUI
import MillerSuite
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension SuiteShowcaseStyle {
    static let blip = SuiteShowcaseStyle(always: .dark, SuiteTheme(background: ["#04060F", "#081230"], surface: "#0F1B40", surfaceStroke: "#313B5B", accent: ["#1C6CF2", "#7A48F0"],
                                  textPrimary: "#ffffff", textSecondary: "#B5C6EE", titleDesign: .standard))
}

extension SuiteShowcaseContent {
    /// - Parameter thanks: takes the place of the "free for everyone" line for someone who already has Pro.
    @MainActor static func blip(thanks: String? = nil) -> SuiteShowcaseContent {
        let own = SuitePlans.bundleID
        return SuiteShowcaseContent(
            appName: "Blip",
            headline: BlipPaywallCopy.headline,
            subheadline: BlipPaywallCopy.subheadline,
            hero: BlipPaywallCopy.hero,
            sections: BlipPaywallCopy.sections,
            featured: [ProAccess.productID],
            preselected: ProAccess.productID,
            bundlesTitle: String(localized: "Or unlock every app I make"),
            bundles: [
                .init(tier: .suite, title: String(localized: "Miller Suite"), detail: String(localized: "Blip and every utility."),
                      art: AnyViewBox(PaywallBundles.wall(.suite, own: own, colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.059, green: 0.639, blue: 0.780)]))),
                .init(tier: .ultimate, title: String(localized: "Ultimate"), detail: String(localized: "Every app and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.ultimate, own: own, colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.627, green: 0.169, blue: 0.878)]))),
            ],
            freeNote: thanks ?? String(localized: "Free for everyone: live stats, and two speed tests a day."),
            supportNote: BlipPaywallCopy.supportNote,
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            privacyURL: URL(string: "https://wemiller.com/privacy/")!)
    }
}

/// The words, apart from the layout so tests can read them.
@MainActor
enum BlipPaywallCopy {
    static var supportNote: String {
        String(localized: "Blip Pro is completely optional. Blip is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the app keeps working either way.")
    }

    #if os(macOS)
    static var headline: String { String(localized: "Know your machine\ninside out") }
    static var subheadline: String { String(localized: "Unlimited tests, a map of every hop, and a Mac that stays awake.") }
    #else
    static var headline: String { String(localized: "Know your device\ninside out") }
    static var subheadline: String { String(localized: "Unlimited tests, a map of every hop, and your history to keep.") }
    #endif

    private static func card(_ title: String, _ detail: String, _ height: CGFloat, _ art: AnyViewBox) -> SuiteShowcaseContent.Card {
        .init(title: title, detail: detail, artHeight: height, art: art)
    }

    /// The card's picture from the private hand-off, or the drawn art in a build without it.
    private static func picture(_ name: String, from: CGFloat = 520, else drawn: some View) -> AnyViewBox {
        #if canImport(UIKit)
        let there = UIImage(named: "Paywall-\(name)") != nil
        #else
        let there = NSImage(named: "Paywall-\(name)") != nil
        #endif
        return there ? AnyViewBox(PaywallPicture(narrow: "Paywall-\(name)", wide: "Paywall-\(name)-wide", from: from)) : AnyViewBox(drawn)
    }

    /// The top picture names Keep Awake, which only the Mac has, so iPhone and iPad keep the drawn one.
    static var hero: AnyViewBox {
        #if os(macOS)
        return picture("hero", else: PaywallHeroArt())
        #else
        return AnyViewBox(PaywallHeroArt())
        #endif
    }

    static var sections: [SuiteShowcaseContent.Section] {
        #if os(macOS)
        return [
            .card(card(String(localized: "Unlimited speed tests"), String(localized: "As many as you like, on a schedule too, with the full history."), 196, picture("unlimited-speed-tests", else: PaywallSpeedArt()))),
            .card(card(String(localized: "Trace every hop"), String(localized: "A live traceroute on a map, with loss and latency. It uses the free Blip Helper."), 206, picture("trace-every-hop", else: PaywallRouteArt()))),
            .pair(card(String(localized: "Keep Awake"), String(localized: "Your Mac stays on. With the free Blip Helper, even with the lid closed."), 168, picture("keep-awake", from: 300, else: PaywallSymbolArt(symbol: "cup.and.saucer.fill", tint: .indigo))),
                  card(String(localized: "Drive health"), String(localized: "SSD health with the free Blip Helper, and tests for external drives."), 168, picture("drive-health", from: 300, else: PaywallSymbolArt(symbol: "internaldrive.fill", tint: .teal)))),
            .pair(card(String(localized: "Cable Speed Test"), String(localized: "Check an Ethernet run against your iperf3 server."), 168, AnyViewBox(PaywallSymbolArt(symbol: "cable.connector", tint: .blue))),
                  card(String(localized: "Shortcuts"), String(localized: "Every Blip action, and ending processes with the free Blip Helper."), 168, AnyViewBox(PaywallSymbolArt(symbol: "wand.and.sparkles", tint: .pink)))),
            .card(card(String(localized: "Your menu bar, your color"), String(localized: "Monochrome, or any color that suits your desktop."), 190, picture("your-menu-bar--your-color", else: PaywallMenuBarArt()))),
        ]
        #else
        return [
            .card(card(String(localized: "Unlimited speed tests"), String(localized: "Internet and disk, as many as you like."), 196, picture("unlimited-speed-tests", else: PaywallSpeedArt()))),
            .card(card(String(localized: "Trace every hop"), String(localized: "A live traceroute on a map, with latency at every hop."), 206, picture("trace-every-hop", else: PaywallRouteArt()))),
            .pair(card(String(localized: "Cable Speed Test"), String(localized: "Check an Ethernet run against your iperf3 server."), 168, AnyViewBox(PaywallSymbolArt(symbol: "cable.connector", tint: .blue))),
                  card(String(localized: "External drives"), String(localized: "Test drives you can reach in Files."), 168, AnyViewBox(PaywallSymbolArt(symbol: "externaldrive.fill", tint: .teal)))),
            .pair(card(String(localized: "History and export"), String(localized: "Keep your full test history and export it."), 168, AnyViewBox(PaywallSymbolArt(symbol: "square.and.arrow.up", tint: .indigo))),
                  card(String(localized: "Shortcuts"), String(localized: "Run Blip from your automations."), 168, AnyViewBox(PaywallSymbolArt(symbol: "wand.and.sparkles", tint: .pink)))),
        ]
        #endif
    }
}
#endif
