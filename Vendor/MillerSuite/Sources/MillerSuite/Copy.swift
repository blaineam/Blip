import Foundation

/// Paywall wording every suite surface must carry (owner rule, 2026-12-10).
/// English source here; the nine store locales come from the shared translation pass.
public enum SuiteCopy {
    public static let supportNote = "Paid features are completely optional. This is one of more than 24 apps maintained by one person in spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way."
    public static let subscriptionOnly = "A subscription. Cancel any time in your Apple Account settings; a one-time unlock inside each app remains available."
    public static let lifetimeNote = "One payment, no subscription and nothing to cancel. It unlocks every app and game in the Miller Suite and Player Won, including ones added later. Gifts arrive as an offer code you can redeem here."
    public static let accessibilityID = "SuiteSupportNote"
}

public extension SuiteCopy {
    enum RenewalPeriod: Sendable { case month, year }

    /// The sentence Apple's 3.1.2(c) wants near the subscribe button: the trial (if any), the price billed afterwards,
    /// that it renews automatically, and where to cancel. `price` is the StoreKit display price, never hard-coded.
    static func renewalLine(period: RenewalPeriod, trialDays: Int?, price: String) -> String {
        func text(_ key: String, _ fallback: String) -> String { NSLocalizedString("suite.renewal.\(key)", bundle: .module, value: fallback, comment: "") }
        let tail = "Renews automatically until you cancel in your Apple Account settings."
        switch (period, trialDays) {
        case (.year, let d?): return String(format: text("trialYear", "%lld-day free trial, then %@ per year. \(tail)"), d, price)
        case (.month, let d?): return String(format: text("trialMonth", "%lld-day free trial, then %@ per month. \(tail)"), d, price)
        case (.year, nil): return String(format: text("year", "%@ per year. \(tail)"), price)
        case (.month, nil): return String(format: text("month", "%@ per month. \(tail)"), price)
        }
    }
}
