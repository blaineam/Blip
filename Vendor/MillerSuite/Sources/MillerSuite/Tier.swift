import Foundation

/// A Miller Suite tier. Tiers are subscriptions, except that Ultimate also has a one-time Lifetime (`SuitePeriod.lifetime`).
public enum SuiteTier: String, Codable, CaseIterable, Sendable, Comparable {
    case suite, playerWon = "playerwon", ultimate

    public static func < (a: SuiteTier, b: SuiteTier) -> Bool { a.rank < b.rank }
    private var rank: Int { switch self { case .suite: 0; case .playerWon: 1; case .ultimate: 2 } }

    /// Whether this tier unlocks apps of `family`.
    public func covers(_ family: AppFamily) -> Bool {
        switch (self, family) {
        case (_, .excluded): false
        case (.ultimate, _): true
        case (.suite, .utility), (.suite, .both): true
        case (.playerWon, .game), (.playerWon, .both): true
        default: false
        }
    }
}

/// App-specific benefits a tier carries beyond "unlock the app's paid features".
public enum SuiteBenefit: Sendable {
    /// Neon Club benefits inside Parlor. Owner said Player Won grants them but hedged ("i think"): unconfirmed.
    /// The Neon Club products themselves stay Parlor-only and are not part of the Suite.
    case neonClub

    public func isGranted(by tier: SuiteTier) -> Bool {
        switch self { case .neonClub: tier == .playerWon || tier == .ultimate }
    }
}

/// `both` is an app that is as much a game as a utility: Miller Suite, Player Won and Ultimate each cover it, and it sells all of them.
public enum AppFamily: String, Codable, Sendable { case utility, game, both, excluded }

public enum SuitePeriod: String, Codable, Sendable {
    case monthly, yearly
    /// One-time, never expires, Ultimate only (owner decision 2026-12-18; giftable via offer codes or an admin comp).
    case lifetime
}

/// Maps bundle ids to families. Scripture Alone is excluded in code, always, whatever is injected.
public struct SuiteCatalog: Sendable {
    public var families: [String: AppFamily]
    public init(families: [String: AppFamily] = [:]) { self.families = families }

    /// Free forever by licensing; never covered, never sold.
    public static func isForeverFree(_ bundleID: String) -> Bool {
        bundleID.lowercased().filter { $0.isLetter || $0.isNumber }.contains("scripturealone")
    }

    /// Registry file shape: `{"games": ["<bundle id>", ...], "utilities": ["<bundle id>", ...]}`. A bundle id in both lists is `both`.
    /// An older copy of this package reads such an id as a game, which changes nothing for the other apps that list it.
    /// The real list is private to the owner and ships with each app, never in this public package.
    public struct Registry: Codable, Sendable { public var games: [String]; public var utilities: [String] }

    public init(registry: Registry) {
        var f: [String: AppFamily] = [:]
        for id in registry.utilities { f[id] = .utility }
        for id in registry.games { f[id] = f[id] == nil || f[id] == .game ? .game : .both }
        self.init(families: f)
    }

    public init(registryJSON data: Data) throws {
        self.init(registry: try JSONDecoder().decode(Registry.self, from: data))
    }

    public func family(of bundleID: String) -> AppFamily? {
        if Self.isForeverFree(bundleID) { return .excluded }
        return families[bundleID]
    }

    /// Bundle ids that may have sold a suite subscription.
    public var sellingBundleIDs: Set<String> {
        Set(families.filter { $0.value != .excluded && !Self.isForeverFree($0.key) }.keys)
    }
}

/// `<bundle id>.suite.<tier>.<period>`
public struct SuiteProductID: Equatable, Sendable {
    public let bundleID: String, tier: SuiteTier, period: SuitePeriod
    public init(bundleID: String, tier: SuiteTier, period: SuitePeriod) {
        self.bundleID = bundleID; self.tier = tier; self.period = period
    }
    /// ASC product ids allow only letters, digits, underscores and periods, so hyphens in a bundle id become underscores.
    public static func safe(_ bundleID: String) -> String { bundleID.replacingOccurrences(of: "-", with: "_") }
    public var string: String { "\(Self.safe(bundleID)).suite.\(tier.rawValue).\(period.rawValue)\(Self.reissueSuffix(bundleID, tier, period))" }

    /// App Store Connect never lets a product id be used twice. An app that lost one sells that plan under the same id with a
    /// number after its period (`…suite.ultimate.monthly2`) and says so in its Info.plist: `MillerSuiteReissuedPlans`, an
    /// array of entries like `ultimate.monthly2`. `string` then gives the app's id on sale. `parse` reads a numbered id from
    /// any app, so a purchase of either form unlocks the same tier. A build without that reading can't use a numbered id.
    static let reissuedKey = "MillerSuiteReissuedPlans"
    private static let declared = Bundle.main.object(forInfoDictionaryKey: reissuedKey) as? [String] ?? []

    /// The number this app declares for a plan, or nothing.
    static func reissueSuffix(_ declared: [String], tier: SuiteTier, period: SuitePeriod) -> String {
        let plain = "\(tier.rawValue).\(period.rawValue)"
        for entry in declared where entry.hasPrefix(plain) {
            let number = entry.dropFirst(plain.count)
            if let n = Int(number), n >= 2, String(n) == number, period != .lifetime { return String(number) }
        }
        return ""
    }

    /// Only the running app's own ids are renumbered: what it declares says nothing about another app's.
    private static func reissueSuffix(_ bundleID: String, _ tier: SuiteTier, _ period: SuitePeriod) -> String {
        guard let own = Bundle.main.bundleIdentifier, safe(own) == safe(bundleID) else { return "" }
        return reissueSuffix(declared, tier: tier, period: period)
    }

    /// `monthly`, `yearly` or `lifetime`; a subscription's may carry a number from 2 up.
    private static func period(_ word: String) -> SuitePeriod? {
        if let plain = SuitePeriod(rawValue: word) { return plain }
        let name = word.prefix { !$0.isNumber }, number = word.dropFirst(name.count)
        guard let n = Int(number), n >= 2, String(n) == number, let p = SuitePeriod(rawValue: String(name)), p != .lifetime else { return nil }
        return p
    }
    /// Does this product belong to the app with this (real) bundle id?
    public func belongs(to realBundleID: String) -> Bool { Self.safe(bundleID) == Self.safe(realBundleID) }

    public static func parse(_ id: String) -> SuiteProductID? {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 5, parts[parts.count - 3] == "suite",
              let tier = SuiteTier(rawValue: parts[parts.count - 2]),
              let period = Self.period(parts[parts.count - 1]) else { return nil }
        let bundle = parts.dropLast(3).joined(separator: ".")
        guard !bundle.isEmpty, !parts.dropLast(3).contains("") else { return nil }
        guard period != .lifetime || tier == .ultimate else { return nil } // Lifetime exists for Ultimate only
        return SuiteProductID(bundleID: bundle, tier: tier, period: period)
    }

    /// Whether this product never expires.
    public var isLifetime: Bool { period == .lifetime }

    /// Tiers an app of `family` offers for sale.
    public static func sellable(in family: AppFamily) -> [SuiteTier] {
        switch family {
        case .utility: [.suite, .ultimate]
        case .game: [.playerWon, .ultimate]
        case .both: [.suite, .playerWon, .ultimate]
        case .excluded: []
        }
    }
}
