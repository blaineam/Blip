import SwiftUI

/// Blip Pro on iPhone/iPad (docs/PRO.md: free is the basic monitor, everything else is Pro, earlier
/// buyers hold it). Screenshot demo mode shows the full app; everyone else asks the cached
/// entitlement (kept fresh by ProStore at launch).
@MainActor
enum MobilePro {
    /// Where the cached entitlement and the free daily allowance live. Tests inject a suite.
    static var defaults: UserDefaults = .standard

    static func allows(_ feature: ProFeature) -> Bool {
        #if DEBUG
        // `-BlipUITestFree 1` is the plain free app even though the UI-test scenario is seeded.
        if UITestMode.value("BlipUITestFree") == "1" { return ProCache.allows(feature, defaults: defaults) }
        #endif
        return DemoSeed.active || ProCache.allows(feature, defaults: defaults)
    }

    static func showSheet() {
        NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
    }

    /// Counts one speed-test run against the free allowance (`SpeedAllowance`: 2 a day per
    /// kind). Pro and demo mode are unlimited. False means today's free runs are spent.
    @discardableResult
    static func consumeSpeedRun(_ kind: SpeedAllowance.Kind) -> Bool {
        SpeedAllowance.consume(kind, isPro: allows(.speedTests), defaults: defaults)
    }

    /// The honest message when the free runs are spent.
    static func spentMessage(_ kind: SpeedAllowance.Kind) -> String {
        switch kind {
        case .internet: return String(localized: "You have used today's 2 free speed tests. Blip Pro removes the daily limit.")
        case .disk: return String(localized: "You have used today's 2 free disk speed tests. Blip Pro removes the daily limit.")
        }
    }
}

/// Thrown by every Shortcuts action when Blip Pro is not unlocked.
enum MobileProRequiredError: Error, CustomLocalizedStringResourceConvertible {
    case required
    var localizedStringResource: LocalizedStringResource {
        "Shortcuts actions are part of Blip Pro. Open Blip and unlock Pro (an optional one-time purchase) to use them."
    }
}

/// A small "locked" row for a feature that is part of Blip Pro: a badge, a line, and a tap that
/// opens the Pro sheet.
struct MobileProLockedButton: View {
    let text: LocalizedStringKey
    let identifier: String
    var body: some View {
        Button { MobilePro.showSheet() } label: {
            HStack(spacing: 8) {
                ProBadge()
                Text(text).font(.footnote).multilineTextAlignment(.leading)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
