import Foundation

/// One thing the showcase paywall can sell: a plan, a one-time unlock or a pack. Plain data, so the screen never touches StoreKit and
/// an app can fill it from whatever store it already has. Every price is the App Store's own text.
public struct SuiteShowcaseOffer: Identifiable, Equatable, Sendable {
    public enum Term: Equatable, Sendable {
        case monthly(trialDays: Int?), yearly(trialDays: Int?)
        /// Paid once, kept for good.
        case once
        /// Paid once and used up, for example one hour of something.
        case consumable
    }
    public let id: String
    /// Short: it sits in a small tile ("Yearly", "Everything").
    public var name: String
    /// The small line under the price. nil picks one from the term ("Each month", "Save 33%", "One time").
    public var detail: String?
    public var displayPrice: String
    public var price: Decimal
    public var term: Term
    public var owned: Bool
    /// The sentence under the button for a one-time purchase. nil uses the standard one. A subscription always shows the standard renewal terms.
    public var terms: String?
    /// The bundle this plan belongs to, or nil for the app's own purchases.
    public var bundle: SuiteTier?

    public init(id: String, name: String, detail: String? = nil, displayPrice: String, price: Decimal, term: Term, owned: Bool = false,
                terms: String? = nil, bundle: SuiteTier? = nil) {
        self.id = id; self.name = name; self.detail = detail; self.displayPrice = displayPrice; self.price = price; self.term = term
        self.owned = owned; self.terms = terms; self.bundle = bundle
    }

    var isSubscription: Bool { switch term { case .monthly, .yearly: true; case .once, .consumable: false } }
    var trialDays: Int? { switch term { case .monthly(let d), .yearly(let d): d; case .once, .consumable: nil } }
    fileprivate var order: Int { switch term { case .monthly: 0; case .yearly: 1; case .once: 2; case .consumable: 3 } }
}

/// Which offers the buy panel shows and which one is selected. Pure, so the rules are unit-tested:
///   1. The app's own purchases come first. A bundle is never preselected.
///   2. Opened from a locked feature, that feature's offer is selected.
///   3. A pack picked in the page joins the panel, and the featured offers stay beside it.
///   4. Nothing already owned is for sale.
public struct SuiteShowcaseSelection: Equatable, Sendable {
    /// At most three tiles fit beside each other on a phone.
    static let maxTiles = 3

    public private(set) var bundle: SuiteTier?
    public private(set) var selected: String?
    /// True once the person has chosen something, so offers that arrive later never change their choice.
    private var chosen = false

    public init() {}

    /// Call when the offers load or change. `focus` is the product behind the locked feature that opened the screen.
    public mutating func settle(offers: [SuiteShowcaseOffer], featured: [String], preselected: String?, focus: String?) {
        func buyable(_ id: String?) -> String? { offers.first { $0.id == id && !$0.owned }?.id }
        if chosen, buyable(selected) != nil { return }
        chosen = false
        if let b = bundle, let first = Self.preferred(offers.filter { $0.bundle == b && !$0.owned }) { selected = first; return }
        bundle = nil
        // Opened on a bundle's plan, for example from a locked app-wide feature: show that bundle's plans with this one selected.
        if let plan = offers.first(where: { $0.id == focus && !$0.owned && $0.bundle != nil }) { bundle = plan.bundle; selected = plan.id; chosen = true; return }
        let own = offers.filter { $0.bundle == nil && !$0.owned }
        selected = buyable(focus) ?? buyable(preselected) ?? featured.lazy.compactMap { buyable($0) }.first ?? Self.preferred(own)
        // An app without purchases of its own still sells the bundles.
        if selected == nil, let b = offers.first(where: { !$0.owned })?.bundle { show(bundle: b, offers: offers); chosen = false }
    }

    /// A tap on a tile, a card or a pack.
    public mutating func pick(_ id: String, offers: [SuiteShowcaseOffer]) {
        guard let offer = offers.first(where: { $0.id == id }), !offer.owned else { return }
        bundle = offer.bundle; selected = id; chosen = true
    }

    /// "See plans" on a bundle: the panel now shows that bundle's plans.
    public mutating func show(bundle tier: SuiteTier, offers: [SuiteShowcaseOffer]) {
        guard let first = Self.preferred(offers.filter { $0.bundle == tier && !$0.owned }) else { return }
        bundle = tier; selected = first; chosen = true
    }

    /// Back from a bundle to the app's own purchases.
    public mutating func leaveBundle(offers: [SuiteShowcaseOffer], featured: [String], preselected: String?) {
        bundle = nil; selected = nil; chosen = false
        settle(offers: offers, featured: featured, preselected: preselected, focus: nil)
    }

    /// Yearly when there is one, otherwise the first by term.
    private static func preferred(_ offers: [SuiteShowcaseOffer]) -> String? {
        let sorted = offers.sorted { $0.order < $1.order }
        return (sorted.first { if case .yearly = $0.term { true } else { false } } ?? sorted.first)?.id
    }

    /// The tiles in the buy panel, in the order they are shown.
    public func tiles(offers: [SuiteShowcaseOffer], featured: [String], preselected: String?) -> [SuiteShowcaseOffer] {
        if let bundle { return offers.filter { $0.bundle == bundle && !$0.owned }.sorted { $0.order < $1.order } }
        var row = featured.compactMap { id in offers.first { $0.id == id && !$0.owned && $0.bundle == nil } }
        if row.isEmpty { row = offers.filter { $0.bundle == nil && !$0.owned }.sorted { $0.order < $1.order } }
        if let pick = offers.first(where: { $0.id == selected && $0.bundle == nil }), !row.contains(where: { $0.id == pick.id }) { row.insert(pick, at: 0) }
        // Too many: drop from the end, but keep the selected offer and the one the app recommends.
        while row.count > Self.maxTiles, let drop = row.lastIndex(where: { $0.id != selected && $0.id != preselected }) { row.remove(at: drop) }
        return Array(row.prefix(Self.maxTiles))
    }
}

/// Everything the buy panel says about an offer. Kept out of the view so the App Review wording is tested.
public enum SuiteShowcaseCopy {
    static let keys: [String: String] = [
        "close": "Close", "tryAgain": "Try again", "plansButton": "Packs and plans", "slow": "Prices haven’t loaded from the App Store.", "restore": "Restore", "restoreLong": "Restore purchases", "redeem": "Redeem code", "terms": "Terms", "privacy": "Privacy",
        "termsLong": "Terms of Use", "privacyLong": "Privacy Policy",
        "monthly": "Monthly", "yearly": "Yearly", "lifetime": "Lifetime",
        "eachMonth": "Each month", "eachYear": "Each year", "oneTime": "One time", "payOnce": "Pay once", "save": "Save %lld%%", "trial": "%lld days free",
        "get": "Get %1$@ for %2$@", "continue": "Continue with %1$@, %2$@", "try": "Try %lld days free",
        "once": "One payment, no subscription.", "consumable": "One payment for one use. It doesn’t renew.",
        "seePlans": "See plans", "back": "Back to %@", "yours": "Yours", "allYours": "Everything here is yours. Thank you.",
        "choose": "Choose what you’d like", "more": "Or unlock more with one plan",
        "apart": "%3$lld%% less a year than %1$@ and %2$@ bought apart",
    ]
    static func text(_ key: String) -> String {
        NSLocalizedString("suite.showcase.\(key)", bundle: .module, value: keys[key] ?? key, comment: "")
    }
    static func text(_ key: String, _ args: CVarArg...) -> String { String(format: text(key), locale: .current, arguments: args) }

    /// The small line in a tile. "Save N%" is worked out from the App Store's prices for the same plan paid monthly.
    public static func detail(_ offer: SuiteShowcaseOffer, among offers: [SuiteShowcaseOffer]) -> String {
        if let d = offer.detail { return d }
        if let d = offer.trialDays { return text("trial", d) }
        switch offer.term {
        case .monthly: return text("eachMonth")
        case .yearly:
            let monthly = offers.first { o in if case .monthly = o.term { o.bundle == offer.bundle } else { false } }
            if let m = monthly, let s = percentLess(offer.price, than: m.price * 12) { return text("save", s) }
            return text("eachYear")
        case .once: return offer.name == text("lifetime") ? text("payOnce") : text("oneTime")
        case .consumable: return text("oneTime")
        }
    }

    /// What the widest bundle saves a year against the two narrower ones bought apart, from the App Store's own yearly prices. nil unless all
    /// three yearly plans are for sale here and it really is less, so an app that sells one of the two never claims it.
    public static func savedTogether(_ offers: [SuiteShowcaseOffer]) -> Int? {
        func yearly(_ tier: SuiteTier) -> Decimal? {
            offers.first { o in if case .yearly = o.term { o.bundle == tier && !o.owned } else { false } }?.price
        }
        guard let games = yearly(.playerWon), let utilities = yearly(.suite), let all = yearly(.ultimate), all > 0, all < games + utilities else { return nil }
        return percentLess(all, than: games + utilities)
    }

    /// Rounded down, so the screen never claims more than is saved. nil below one percent.
    static func percentLess(_ price: Decimal, than full: Decimal) -> Int? {
        guard price > 0, price < full else { return nil }
        var exact = (full - price) / full * 100, whole = Decimal()
        NSDecimalRound(&whole, &exact, 0, .down)
        let percent = NSDecimalNumber(decimal: whole).intValue
        return percent >= 1 ? percent : nil
    }

    public static func button(_ offer: SuiteShowcaseOffer) -> String {
        if let d = offer.trialDays { return text("try", d) }
        return offer.isSubscription ? text("continue", offer.name, offer.displayPrice) : text("get", offer.name, offer.displayPrice)
    }

    /// Next to the button: the trial, the price, automatic renewal and where to cancel (App Review 3.1.2(c)), or that nothing renews.
    public static func terms(_ offer: SuiteShowcaseOffer) -> String {
        switch offer.term {
        case .monthly(let d): SuiteCopy.renewalLine(period: .month, trialDays: d, price: offer.displayPrice)
        case .yearly(let d): SuiteCopy.renewalLine(period: .year, trialDays: d, price: offer.displayPrice)
        case .once: offer.terms ?? text("once")
        case .consumable: offer.terms ?? text("consumable")
        }
    }
}
