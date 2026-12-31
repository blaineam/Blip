import Foundation

/// People who bought an app before it went freemium keep everything, forever. One rule for every app.
///
/// Apple's signed `AppTransaction` is the proof. Three things about it decide the shape of this file:
/// - `originalAppVersion` is the marketing version ("7.5.2") for a purchase made on a Mac and the build number
///   ("780") everywhere else. One purchase covers every platform, so either form can turn up on either device:
///   the form of the value picks the cutoff, not the device that reads it.
/// - `originalPurchaseDate` says the same thing without depending on version numbering, so either one is enough.
/// - TestFlight and App Review run in the sandbox, where the version is always "1.0" and the date is a
///   placeholder. The real purchase is invisible there; see `testerHadAppBefore`.
public enum SuiteGrandfather {
    public enum Environment: Sendable { case production, sandbox, xcode }

    /// Where the freemium cutoff sits for one app.
    public struct Cutoff: Sendable {
        /// The first build that is NOT paid up-front (compared with a build-number original version).
        public var firstFreeBuild: Int?
        /// The first marketing version that is NOT paid up-front (compared with a dotted original version).
        public var firstFreeMacVersion: String?
        /// The moment the app stopped costing money to download. Anyone whose original purchase is earlier paid.
        public var freeSince: Date?
        /// The download still has a price, so everyone with an App Store purchase paid, whatever its version or date.
        /// Turn this off in the same release that makes the download free, with `freeSince` set to that moment.
        public var stillPaid: Bool
        public init(firstFreeBuild: Int? = nil, firstFreeMacVersion: String? = nil, freeSince: Date? = nil, stillPaid: Bool = false) {
            self.firstFreeBuild = firstFreeBuild; self.firstFreeMacVersion = firstFreeMacVersion
            self.freeSince = freeSince; self.stillPaid = stillPaid
        }
    }

    /// `unknown` means the purchase record could not be read or verified (offline, App Store unreachable). It is
    /// not a "no": an app should keep its last answer rather than lock out someone who paid.
    public enum Answer: Equatable, Sendable { case yes, no, unknown }

    /// Pure decision for a real App Store purchase, tested without StoreKit. A record that proves nothing never
    /// grandfathers (the app's own lifetime and the Suite still work).
    public static func isGrandfathered(originalAppVersion: String?, originalPurchaseDate: Date? = nil,
                                       environment: Environment, cutoff: Cutoff) -> Bool {
        guard environment == .production else { return false }
        if cutoff.stillPaid { return true }
        if let bought = originalPurchaseDate, let since = cutoff.freeSince, bought < since { return true }
        guard let original = originalAppVersion?.trimmingCharacters(in: .whitespaces), !original.isEmpty,
              original.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }) else { return false }
        if original.contains(".") {
            guard let cut = cutoff.firstFreeMacVersion else { return false }
            return compare(original, cut) == .orderedAscending
        }
        guard let cut = cutoff.firstFreeBuild, let build = Int(original) else { return false }
        return build < cut
    }

    /// Sandbox only: TestFlight hides the tester's real purchase, so app data that is older than the free era
    /// stands in for it. App Review installs fresh, so reviewers still meet the paywall, and App Store installs
    /// never reach this rule.
    public static func testerHadAppBefore(appDataCreated: Date?, environment: Environment, cutoff: Cutoff) -> Bool {
        guard environment == .sandbox, let created = appDataCreated, let since = cutoff.freeSince else { return false }
        return created < since
    }

    /// Dotted-number comparison ("2.10" > "2.9").
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    /// When this install's own data container was made. It survives updates, including a TestFlight build installed
    /// over the App Store one. nil outside a container (an unsandboxed Mac build), where the home folder proves nothing.
    static func appDataCreated() -> Date? {
        #if os(macOS)
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil else { return nil }
        #endif
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return [home, home.appendingPathComponent("Library"), home.appendingPathComponent("Documents")]
            .compactMap { try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate }
            .min()
    }
}

#if canImport(StoreKit)
import StoreKit

extension SuiteGrandfather {
    /// Reads the device's verified AppTransaction and applies the cutoff.
    public static func answer(cutoff: Cutoff) async -> Answer {
        guard let result = try? await AppTransaction.shared, case .verified(let tx) = result else { return .unknown }
        let env: Environment
        switch tx.environment { case .production: env = .production; case .sandbox: env = .sandbox; default: env = .xcode }
        let paid = isGrandfathered(originalAppVersion: tx.originalAppVersion, originalPurchaseDate: tx.originalPurchaseDate,
                                   environment: env, cutoff: cutoff)
            || testerHadAppBefore(appDataCreated: appDataCreated(), environment: env, cutoff: cutoff)
        return paid ? .yes : .no
    }

    public static func check(cutoff: Cutoff) async -> Bool { await answer(cutoff: cutoff) == .yes }
}
#endif
