import Foundation

// The App Store review request, for an app that keeps no rating manager of its own. Give one to `SuiteOfferCenter` and the center asks at
// the same calm moments it already knows, so the plans and the request can never land together.
//   1. Everyone who qualifies is asked the same way, whether or not they paid. No question comes first and nothing is given for it.
//   2. Only after something was finished in this session and its result was closed. Never at launch, over work, or after an error.
//   3. Never within a week of the plans, in either direction (`SuiteOfferPolicy`), nor twice for one version.
// Apple decides whether its prompt appears, at most three times a year, and never says which; what is kept here is that the app asked.
// The gates and the stored keys are MillerKit's `RatingManager`, so an app can move from one to the other without starting over.

/// How much use comes before a request.
public struct SuiteReviewRules: Equatable, Sendable {
    public var launches: Int
    /// Days since the first launch.
    public var days: Int
    /// Things finished in all.
    public var successes: Int
    public var daysBetween: Int

    public init(launches: Int = 10, days: Int = 7, successes: Int = 3, daysBetween: Int = 120) {
        self.launches = max(1, launches); self.days = max(0, days); self.successes = max(1, successes); self.daysBetween = max(1, daysBetween)
    }
    public static let utility = SuiteReviewRules()
    public static let game = SuiteReviewRules(launches: 5, days: 2, successes: 5)
}

@MainActor
public final class SuiteReviewAsk {
    public enum Decision: Equatable, Sendable { case ask, notEnoughUse, askedRecently, askedForThisVersion }

    private enum Key {
        static let launches = "millerkit.rating.launches", firstLaunch = "millerkit.rating.firstLaunchDate"
        static let successes = "millerkit.rating.significantActions", lastVersion = "millerkit.rating.lastPromptedVersion"
        static let lastAsk = "millerkit.rating.lastAttemptDate", asks = "millerkit.rating.attemptCount"
    }

    public let rules: SuiteReviewRules
    private let defaults: UserDefaults
    private let version: String
    private let now: () -> Date
    private var launchCounted = false

    public init(rules: SuiteReviewRules = .utility, defaults: UserDefaults = .standard,
                version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
                now: @escaping () -> Date = { Date() }) {
        self.rules = rules; self.defaults = defaults; self.version = version; self.now = now
    }

    /// Counts this launch once, however many windows open.
    public func recordLaunch() {
        guard !launchCounted else { return }
        launchCounted = true
        if defaults.object(forKey: Key.firstLaunch) == nil { defaults.set(now(), forKey: Key.firstLaunch) }
        defaults.set(defaults.integer(forKey: Key.launches) + 1, forKey: Key.launches)
    }

    public func recordSuccess() { defaults.set(defaults.integer(forKey: Key.successes) + 1, forKey: Key.successes) }

    /// Starts the wait. Called only together with the request itself.
    public func recordAsk() {
        defaults.set(now(), forKey: Key.lastAsk)
        defaults.set(version, forKey: Key.lastVersion)
        defaults.set(defaults.integer(forKey: Key.asks) + 1, forKey: Key.asks)
    }

    public var decision: Decision {
        guard let first = defaults.object(forKey: Key.firstLaunch) as? Date, days(since: first) >= rules.days,
              defaults.integer(forKey: Key.launches) >= rules.launches,
              defaults.integer(forKey: Key.successes) >= rules.successes else { return .notEnoughUse }
        if defaults.string(forKey: Key.lastVersion) == version { return .askedForThisVersion }
        if let last = defaults.object(forKey: Key.lastAsk) as? Date, days(since: last) < rules.daysBetween { return .askedRecently }
        return .ask
    }

    /// Whole days. A clock set back reads as "just now", never as long ago.
    private func days(since past: Date) -> Int { Int(max(0, now().timeIntervalSince(past)) / 86_400) }
}
