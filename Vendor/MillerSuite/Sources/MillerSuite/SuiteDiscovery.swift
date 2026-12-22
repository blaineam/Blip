import Foundation

// Quiet discoverability for the optional paid layer (owner rule, 2026-12-19): people should be able to find out that a paid
// upgrade exists without being nagged.
//   1. Paid features show in place, where they would be used, with a small badge; a tap opens a short sheet about the upgrade.
//   2. One gentle, dismissible line after a real win (for example a third saved song). Closing it ends it for good.
//   3. An always-there row at the top of Settings, for the curious.
//   4. Nothing at launch and nothing on a timer. Since 2026-12-22 the plans are also offered, rarely, to people who use the app a lot:
//      see SuiteOffer.swift.
// The rules live in `SuiteNudgePolicy` (pure, tested). The views below are thin.

/// Where a nudge's progress is kept. Defaults to the app's own `UserDefaults`; tests use `SuiteMemoryNudgeStore`.
public protocol SuiteNudgeStore: AnyObject, Sendable {
    func int(_ key: String) -> Int
    func set(_ value: Int, for key: String)
    func bool(_ key: String) -> Bool
    func set(_ value: Bool, for key: String)
}

public final class SuiteDefaultsNudgeStore: SuiteNudgeStore, @unchecked Sendable {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func int(_ key: String) -> Int { defaults.integer(forKey: key) }
    public func set(_ value: Int, for key: String) { defaults.set(value, forKey: key) }
    public func bool(_ key: String) -> Bool { defaults.bool(forKey: key) }
    public func set(_ value: Bool, for key: String) { defaults.set(value, forKey: key) }
}

public final class SuiteMemoryNudgeStore: SuiteNudgeStore, @unchecked Sendable {
    private let lock = NSLock()
    private var ints: [String: Int] = [:], bools: [String: Bool] = [:]
    public init() {}
    public func int(_ key: String) -> Int { lock.withLock { ints[key] ?? 0 } }
    public func set(_ value: Int, for key: String) { lock.withLock { ints[key] = value } }
    public func bool(_ key: String) -> Bool { lock.withLock { bools[key] ?? false } }
    public func set(_ value: Bool, for key: String) { lock.withLock { bools[key] = value } }
}

/// One nudge per app, shown at most once. It becomes eligible only after `winsRequired` real wins, only for someone who does not
/// already have the paid features, and never again once closed or once it has been shown and acted on.
public struct SuiteNudgePolicy: Sendable {
    public let appID: String
    public let winsRequired: Int
    private let store: SuiteNudgeStore

    public init(appID: String, winsRequired: Int = 3, store: SuiteNudgeStore = SuiteDefaultsNudgeStore()) {
        self.appID = appID; self.winsRequired = max(1, winsRequired); self.store = store
    }

    private func key(_ name: String) -> String { "suite.discover.\(appID).\(name)" }

    public var wins: Int { store.int(key("wins")) }
    public var isClosed: Bool { store.bool(key("closed")) }

    /// Count a real win: a saved song, an exported file, a finished edit. Call it from the success path, never from launch or a timer.
    public func recordWin() {
        guard !isClosed else { return }
        store.set(wins + 1, for: key("wins"))
    }

    /// For apps that already know the running total (songs saved so far): raises the count to it, never lowers it. Safe to call every time
    /// the screen that shows the nudge appears.
    public func recordTotal(_ total: Int) {
        guard !isClosed, total > wins else { return }
        store.set(total, for: key("wins"))
    }

    /// Whether the one gentle line may be on screen right now.
    public func shouldShow(unlocked: Bool) -> Bool {
        !unlocked && !isClosed && wins >= winsRequired
    }

    /// The person closed the line, or followed it to the upgrade sheet: it is done for good.
    public func close() { store.set(true, for: key("closed")) }
}

/// Wording, English source; the nine store locales are in Localizable.xcstrings (machine-written, not native-reviewed).
public enum SuiteDiscoveryCopy {
    /// The paid layer's name in that app ("Plus", "Pro"); apps pass their own, "Plus" is the default.
    public static let defaultPlanName = "Plus"
    public static func settingsDetail() -> String { text("settingsDetail", "Optional extras. Everything else stays free.") }
    public static func nudge(appName: String, planName: String) -> String {
        String(format: text("nudge", "Enjoying %1$@? %2$@ adds optional extras whenever you want them."), appName, planName)
    }
    public static func learnMore(planName: String) -> String { String(format: text("learnMore", "See %@"), planName) }
    /// The plain row or menu item that opens the plans.
    public static func plans() -> String { text("plans", "Plans") }
    public static func dismiss() -> String { text("dismiss", "Dismiss") }
    public static func lockedHint(planName: String) -> String { String(format: text("lockedHint", "Part of %@. Double-tap to learn more."), planName) }

    private static func text(_ key: String, _ fallback: String) -> String {
        NSLocalizedString("suite.discover.\(key)", bundle: .module, value: fallback, comment: "")
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// A small capsule that marks a paid feature in place. Uses the app's own accent, never yellow or gold.
public struct SuitePlusBadge: View {
    private let theme: SuiteTheme
    private let planName: String
    public init(theme: SuiteTheme, planName: String = SuiteDiscoveryCopy.defaultPlanName) { self.theme = theme; self.planName = planName }

    public var body: some View {
        Text(planName)
            .font(.system(size: 10, weight: .bold, design: theme.titleDesign.fontDesign))
            .textCase(.uppercase)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(Color(suiteHex: theme.onAccent))
            .background(LinearGradient(colors: theme.accent.map { Color(suiteHex: $0) } + (theme.accent.count == 1 ? [Color(suiteHex: theme.accent[0])] : []),
                                       startPoint: .leading, endPoint: .trailing), in: Capsule())
            .accessibilityHidden(true)   // the row it sits in carries the spoken hint
    }
}

public extension View {
    /// Marks a feature as part of the optional paid layer. When `isLocked`, it wears the badge and a tap opens the upgrade sheet
    /// (`onTap`) instead of the feature; when unlocked it is untouched. Nothing appears unless the person looks at that feature.
    @ViewBuilder
    func suitePlusBadged(isLocked: Bool, theme: SuiteTheme, planName: String = SuiteDiscoveryCopy.defaultPlanName,
                         alignment: Alignment = .topTrailing, onTap: @escaping () -> Void) -> some View {
        if isLocked {
            self.overlay(alignment: alignment) { SuitePlusBadge(theme: theme, planName: planName).padding(4) }
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(SuiteDiscoveryCopy.lockedHint(planName: planName))
        } else {
            self
        }
    }
}

/// The always-there row for the top of Settings. Plain, one line plus a detail line; opens the upgrade sheet.
public struct SuitePlusRow: View {
    private let theme: SuiteTheme
    private let planName: String
    private let action: () -> Void
    public init(theme: SuiteTheme, planName: String = SuiteDiscoveryCopy.defaultPlanName, action: @escaping () -> Void) {
        self.theme = theme; self.planName = planName; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(planName).font(.system(.body, design: theme.titleDesign.fontDesign, weight: .semibold))
                        SuitePlusBadge(theme: theme, planName: planName)
                    }
                    Text(SuiteDiscoveryCopy.settingsDetail()).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The one gentle line, shown inline after a real win (not a pop-up, not a sheet, nothing that covers the screen). It reads the
/// policy itself and removes itself for good when closed or followed.
public struct SuiteNudgeLine: View {
    private let appName: String
    private let planName: String
    private let theme: SuiteTheme
    private let policy: SuiteNudgePolicy
    private let unlocked: Bool
    private let onLearnMore: () -> Void
    @State private var closed = false

    public init(appName: String, planName: String = SuiteDiscoveryCopy.defaultPlanName, theme: SuiteTheme, policy: SuiteNudgePolicy,
                unlocked: Bool, onLearnMore: @escaping () -> Void) {
        self.appName = appName; self.planName = planName; self.theme = theme; self.policy = policy; self.unlocked = unlocked
        self.onLearnMore = onLearnMore
    }

    public var body: some View {
        if !closed && policy.shouldShow(unlocked: unlocked) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(SuiteDiscoveryCopy.nudge(appName: appName, planName: planName)).font(.footnote).foregroundStyle(.secondary)
                Button(SuiteDiscoveryCopy.learnMore(planName: planName)) { policy.close(); closed = true; onLearnMore() }
                    .font(.footnote.weight(.semibold)).buttonStyle(.plain).foregroundStyle(Color(suiteHex: theme.accent[0]))
                Spacer(minLength: 0)
                Button { policy.close(); closed = true } label: { Image(systemName: "xmark").font(.caption2.weight(.bold)) }
                    .buttonStyle(.plain).foregroundStyle(.tertiary)
                    .accessibilityLabel(SuiteDiscoveryCopy.dismiss())
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(suiteHex: theme.surface).opacity(0.6), in: RoundedRectangle(cornerRadius: theme.cornerRadius * 0.6))
            .transition(.opacity)
        }
    }
}
#endif
