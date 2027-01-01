import Foundation

/// What each app implements so the Suite can plug into its own unlock. Apps keep their existing stores.
public protocol SuiteAppEntitlement: Sendable {
    var appID: String { get }
    /// The app's own one-time unlock(s); informational, for paywall copy.
    var ownProductIDs: [String] { get }
    func hasOwnEntitlement() async -> Bool
}

/// The app's own StoreKit purchases of suite products, as raw JWS.
public protocol SuiteOwnSource: Sendable {
    func currentTransactions() async -> [SuiteJWSPair]
    /// Signed transactions of this app's suite purchases (one-time and subscriptions) that Apple has since refunded or
    /// revoked. Only what Apple says for certain: when StoreKit does not answer, return nothing, which changes nothing.
    func revokedTransactions() async -> [String]
}

extension SuiteOwnSource {
    public func revokedTransactions() async -> [String] { [] }
}

public struct SuiteJWSPair: Equatable, Sendable {
    public var transaction: String, renewal: String?
    public init(transaction: String, renewal: String?) { self.transaction = transaction; self.renewal = renewal }
}

/// Collects, verifies, merges and shares the entitlement.
public actor SuiteAccess {
    private var verifier: SuiteVerifier
    /// Asks Apple what kind of install this is; replaced in tests.
    private var install: @Sendable () async -> SuiteEnvironment? = { await SuiteEnvironment.ofThisInstall() }
    private let stores: [SuiteEntitlementStore]
    private let own: SuiteOwnSource?
    private let catalog: SuiteCatalog
    private let clock: @Sendable () -> Date
    /// The plan this app runs on: the best one that covers its family, or the best of all when none does.
    public private(set) var current: SuiteEntitlement?
    /// Every plan that verified in the last refresh. Plans of different families run side by side, and in TestFlight and
    /// debug builds a real purchase can sit beside a longer test one, so access is never decided by one of them alone.
    private var plans: [SuiteEntitlement] = []
    private let family: AppFamily?
    public private(set) var lastErrors: [String] = []

    public init(verifier: SuiteVerifier, stores: [SuiteEntitlementStore], own: SuiteOwnSource? = nil,
                catalog: SuiteCatalog, family: AppFamily? = nil, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.verifier = verifier; self.stores = stores; self.own = own; self.catalog = catalog; self.clock = clock
        self.family = family ?? Bundle.main.bundleIdentifier.flatMap(catalog.family(of:))
    }

    func setInstallLookup(_ lookup: @escaping @Sendable () async -> SuiteEnvironment?) { install = lookup }

    /// Re-reads every source, drops what fails verification, and writes the best plans back to stores that are behind.
    /// Returns `current`.
    @discardableResult
    public func refresh() async -> SuiteEntitlement? {
        // An unreadable answer is asked again next time; a sandbox install stays one.
        if verifier.followsInstall, !verifier.acceptedEnvironments.contains(.sandbox), await install() == .sandbox {
            verifier.acceptedEnvironments.insert(.sandbox)
        }
        let verifier = self.verifier
        let now = clock()
        var errors: [String] = []
        var verified: [SuiteEntitlement] = []

        // Refunds first: they decide which copies still count.
        var revoked: [String: Date] = [:]
        /// The newest proof per purchase: Apple signs the same refund again now and then, and one is enough.
        var proofs: [String: String] = [:]
        var known: [[String]?] = []
        func learn(_ transaction: String) {
            guard !proofs.values.contains(transaction), let r = verifier.revocation(transaction, at: now) else { return }
            if let date = revoked[r.purchase], date >= r.date { return }
            revoked[r.purchase] = r.date
            proofs[r.purchase] = transaction
        }
        for transaction in await own?.revokedTransactions() ?? [] { learn(transaction) }
        for store in stores {
            do {
                let kept = try await store.loadRevocations()
                kept.forEach(learn)
                known.append(kept)
            } catch { errors.append("\(store.name): \(error)"); known.append(nil) }
        }

        /// `loaded` false means the store could not be read. `held` verified here; `stored` is whatever it holds, and
        /// `unknownSeller` marks an Apple-signed one this app's registry cannot accept.
        struct Read {
            var store: SuiteEntitlementStore
            /// nil is the one record every version of the package reads; the others are kept per family.
            var slot: AppFamily?
            var loaded = false
            var held: SuiteEntitlement?
            var stored: SuiteEntitlement?
            var unknownSeller = false
        }
        var reads: [Read] = []

        func consider(_ tx: String, _ renewal: String?) throws -> SuiteEntitlement {
            let e = try verifier.verify(transactionJWS: tx, renewalJWS: renewal, at: now)
            if verifier.isStale(e, revoked: revoked) { throw SuiteError.revoked }
            verified.append(e)
            return e
        }

        for pair in await own?.currentTransactions() ?? [] {
            do { _ = try consider(pair.transaction, pair.renewal) } catch { errors.append("verify: \(error)") }
        }
        for (index, store) in stores.enumerated() {
            if let kept = known[index], !proofs.values.allSatisfy(kept.contains) {
                do { try await store.saveRevocations(proofs.sorted { $0.key < $1.key }.map(\.value)) }
                catch { errors.append("\(store.name) save: \(error)") }
            }
            for slot: AppFamily? in [nil, .utility, .game] {
                var read = Read(store: store, slot: slot)
                do {
                    let stored: SuiteEntitlement?
                    if let slot { stored = try await store.load(family: slot) } else { stored = try await store.load() }
                    read.loaded = true
                    if let stored, verifier.isStale(stored, revoked: revoked) {
                        errors.append("verify: \(SuiteError.revoked)")
                        do {
                            if let slot { try await store.clear(family: slot) } else { try await store.clear() }
                        } catch { errors.append("\(store.name) save: \(error)") }
                    } else if let stored {
                        read.stored = stored
                        do { read.held = try consider(stored.transactionJWS, stored.renewalJWS) }
                        catch {
                            errors.append("verify: \(error)")
                            if case SuiteError.wrongBundle = error { read.unknownSeller = true }
                        }
                    }
                } catch { errors.append("\(store.name): \(error)") }
                reads.append(read)
            }
        }
        func best(of plans: [SuiteEntitlement]) -> SuiteEntitlement? {
            plans.reduce(nil) { best, plan in best.map { plan.isBetter(than: $0) ? plan : $0 } ?? plan }
        }
        let real = verified.filter { $0.environment == .production }
        for read in reads {
            // A real purchase is what gets passed on, even beside a longer test one.
            let fits: (SuiteEntitlement) -> Bool = { plan in read.slot.map(plan.tier.covers) ?? true }
            guard let share = best(of: real.filter(fits)) ?? best(of: verified.filter(fits)) else { continue }
            if share.environment != .production {
                // A test purchase never replaces a real record, nor one that could not be read.
                guard read.loaded, read.stored?.environment != .production else { continue }
            }
            if let held = read.held, !share.isBetter(than: held),
               !(share.environment == .production && held.environment != .production) { continue }
            // An app with an older registry must not replace a better purchase with a lesser one.
            if read.unknownSeller, let other = read.stored, other.isActive(at: now), other.isBetter(than: share),
               other.environment == share.environment { continue }
            do {
                if let slot = read.slot { try await read.store.save(share, family: slot) } else { try await read.store.save(share) }
            } catch { errors.append("\(read.store.name) save: \(error)") }
        }
        plans = verified
        let mine = family.map { family in verified.filter { $0.tier.covers(family) } } ?? []
        current = best(of: mine) ?? best(of: verified)
        lastErrors = errors
        return current
    }

    /// Whether the suite entitlement covers the app with this bundle id right now.
    public func covers(bundleID: String) -> Bool {
        guard let family = catalog.family(of: bundleID) else { return false }
        return plans.contains { $0.covers(family: family, at: clock()) }
    }

    /// Whether the current entitlement carries a benefit (e.g. Neon Club in Parlor).
    public func grants(_ benefit: SuiteBenefit) -> Bool {
        plans.contains { $0.isActive(at: clock()) && benefit.isGranted(by: $0.tier) }
    }

    // Deliberately no join/guest API: multiplayer checks happen only when the STARTER creates a game
    // (`isUnlocked`/`grants`); invited players always join free and never call into the suite.

    /// The one call apps make: their own unlock OR the suite.
    public func isUnlocked(for app: SuiteAppEntitlement) async -> Bool {
        if SuiteCatalog.isForeverFree(app.appID) { return true } // never gated at all
        if covers(bundleID: app.appID) { return true }
        return await app.hasOwnEntitlement()
    }

    /// Paywall hint: the stored entitlement is near its end and not renewed in this app.
    public func shouldSuggestRefresh() -> Bool { current?.needsRefreshHint(at: clock()) ?? false }
}
