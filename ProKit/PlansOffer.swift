//
//  PlansOffer.swift
//  Blip
//
//  Shows Blip Pro on its own, rarely, to someone who uses Blip a lot and has bought nothing. The
//  rule itself (how much use, how rarely, never to a buyer, never near a review request) is the
//  shared MillerSuite package's SuiteOffer.
//
//  Mac: opening the menu bar panel is the use. The offer is a line at the foot of the panel, ready
//  the next time it opens, never a window over other work. iPhone and iPad: a finished test is the
//  use, and moving to another tab is the calm moment.
//

import SwiftUI
#if (APPSTORE || os(iOS)) && canImport(MillerSuite)
import MillerSuite
#endif

@MainActor
enum PlansOffer {
    #if (APPSTORE || os(iOS)) && canImport(MillerSuite)
    #if os(macOS)
    private static let rules = SuiteOfferRules(daysOfUse: 5, wins: 20, repeats: [.init(days: 30, wins: 50), .init(days: 90, wins: 50)])
    #else
    private static let rules = SuiteOfferRules.utility
    #endif

    static let center = makeCenter()

    private static func makeCenter() -> SuiteOfferCenter {
        let center = SuiteOfferCenter(
            policy: SuiteOfferPolicy(appID: MillerSuiteFacts.bundleID, rules: rules),
            productIDs: [ProAccess.productID],
            screenIsClear: {
                #if os(macOS)
                true   // decided while the panel is closed; it only fills a line in the panel
                #else
                SuiteScreen.isClear
                #endif
            },
            ownership: {
                await ProStore.shared.refresh()
                return await .check(alreadyPaid: ProStore.shared.isPro)
            })
        #if DEBUG
        center.isEnabled = !UITestMode.isActive
        #endif
        return center
    }

    static func finishedSomething() { center.finishedSomething() }
    static func calmMoment() { center.calmMoment() }
    static func startedSomething() { center.startedSomething() }
    static func plansOpened() { center.plansOpened() }
    static var mayAskForReview: Bool { center.mayAskForReview }

    /// The Mac panel closed: an offer that was on it is done, and otherwise this counts as use and may ready one for next time.
    static func panelClosed() {
        if center.isPresented { center.isPresented = false; return }
        center.finishedSomething()
        center.calmMoment()
    }
    #else
    // The Mac direct download sells nothing, so it never offers.
    static func finishedSomething() {}
    static func calmMoment() {}
    static func startedSomething() {}
    static func plansOpened() {}
    static var mayAskForReview: Bool { true }
    static func panelClosed() {}
    #endif
}

#if os(macOS)
/// The Mac offer: one line at the foot of the panel, like the suggestions, with its own close button.
struct PlansOfferLine: View {
    var body: some View {
        #if APPSTORE && canImport(MillerSuite)
        if PlansOffer.center.isPresented {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 11)).foregroundStyle(ProPalette.blue).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Blip is free for the basics. Pro unlocks everything else.")
                        .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                    Button("See Blip Pro") {
                        PlansOffer.center.isPresented = false
                        NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
                    }
                    .buttonStyle(.link).font(.system(size: 11, weight: .semibold))
                    .accessibilityIdentifier("popover.offer.open")
                }
                Spacer(minLength: 0)
                Button { PlansOffer.center.isPresented = false } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(SuiteDiscoveryCopy.dismiss())
                    .accessibilityIdentifier("popover.offer.close")
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 8).padding(.top, 4)
        }
        #endif
    }
}
#endif
