import Foundation

/// Rebuilds a `SuiteEntitlement` from Apple's JWS pair and refuses anything that does not check out.
/// Stored or synced entitlements are never trusted as stored: every one goes through here.
public struct SuiteVerifier: Sendable {
    public let trust: SuiteTrust
    public let allowedBundleIDs: Set<String>
    public internal(set) var acceptedEnvironments: Set<SuiteEnvironment>
    /// Set by `forThisBuild`: `SuiteAccess` may add sandbox once Apple says this install is a sandbox one.
    var followsInstall = false

    /// `acceptedEnvironments`: production builds pass `[.production]`; debug builds may add sandbox/Xcode.
    public init(trust: SuiteTrust, allowedBundleIDs: Set<String>, acceptedEnvironments: Set<SuiteEnvironment> = [.production]) {
        self.trust = trust; self.allowedBundleIDs = allowedBundleIDs; self.acceptedEnvironments = acceptedEnvironments
    }

    /// Verifier for the running build: environments from `SuiteEnvironment.forThisBuild`. Prefer this over listing environments in the app.
    public static func forThisBuild(trust: SuiteTrust, allowedBundleIDs: Set<String>) -> SuiteVerifier {
        var verifier = SuiteVerifier(trust: trust, allowedBundleIDs: allowedBundleIDs, acceptedEnvironments: SuiteEnvironment.forThisBuild)
        verifier.followsInstall = true
        return verifier
    }

    private struct TxPayload: Decodable {
        var bundleId: String, productId: String, originalTransactionId: String
        var expiresDate: Double?, revocationDate: Double?, environment: String?
    }
    private struct PurchasePayload: Decodable {
        var productId: String, originalTransactionId: String
        var transactionId: String?, environment: String?, revocationDate: Double?

        /// What a refund takes back: a one-time purchase as a whole, but only the one paid period of a subscription, because
        /// all its renewals share the original transaction id. nil when it is not a suite product or does not say.
        var purchase: String? {
            guard let product = SuiteProductID.parse(productId),
                  let id = product.isLifetime ? originalTransactionId : transactionId else { return nil }
            return "\(environment ?? "") \(id)"
        }
    }

    /// The refunded or revoked purchase an Apple-signed transaction proves, and when Apple signed that; nil for anything else.
    func revocation(_ transactionJWS: String, at now: Date) -> (purchase: String, date: Date)? {
        guard let tx = try? CompactJWS(transactionJWS), (try? verifySignature(tx, trust: trust, at: now)) != nil,
              let p = try? JSONDecoder().decode(PurchasePayload.self, from: tx.payload),
              let purchase = p.purchase, let revoked = p.revocationDate else { return nil }
        return (purchase, tx.signedAt ?? Date(timeIntervalSince1970: revoked / 1000))
    }

    /// Whether Apple has said since signing this transaction that its purchase was revoked, i.e. it is a stale copy. One
    /// Apple signs afterwards (a reversed refund) counts again, and so does every other period of the subscription.
    func isStale(_ entitlement: SuiteEntitlement, revoked: [String: Date]) -> Bool {
        guard let tx = try? CompactJWS(entitlement.transactionJWS),
              let purchase = (try? JSONDecoder().decode(PurchasePayload.self, from: tx.payload))?.purchase,
              let date = revoked[purchase] else { return false }
        return tx.signedAt.map { $0 <= date } ?? true
    }

    private struct RenewalPayload: Decodable {
        var originalTransactionId: String?, autoRenewStatus: Int?, gracePeriodExpiresDate: Double?
    }

    public func verify(transactionJWS: String, renewalJWS: String?, at now: Date = Date()) throws -> SuiteEntitlement {
        let tx = try CompactJWS(transactionJWS)
        try verifySignature(tx, trust: trust, at: now)
        guard let p = try? JSONDecoder().decode(TxPayload.self, from: tx.payload) else { throw SuiteError.malformed }
        guard allowedBundleIDs.contains(p.bundleId), !SuiteCatalog.isForeverFree(p.bundleId) else { throw SuiteError.wrongBundle(p.bundleId) }
        guard let product = SuiteProductID.parse(p.productId), product.belongs(to: p.bundleId) else { throw SuiteError.notASuiteProduct(p.productId) }
        guard p.revocationDate == nil else { throw SuiteError.revoked }
        guard let env = SuiteEnvironment(rawValue: p.environment ?? ""), acceptedEnvironments.contains(env) else {
            throw SuiteError.wrongEnvironment(p.environment ?? "none")
        }
        // A lifetime is a non-consumable: Apple gives it no expiry. Anything else must have one.
        guard p.expiresDate != nil || product.isLifetime else { throw SuiteError.malformed }
        guard p.expiresDate == nil || !product.isLifetime else { throw SuiteError.malformed }

        var renews = false
        var grace: Date?
        if let renewalJWS, !product.isLifetime {
            let r = try CompactJWS(renewalJWS)
            try verifySignature(r, trust: trust, at: now)
            guard let rp = try? JSONDecoder().decode(RenewalPayload.self, from: r.payload),
                  rp.originalTransactionId == p.originalTransactionId else { throw SuiteError.renewalMismatch }
            renews = rp.autoRenewStatus == 1
            grace = rp.gracePeriodExpiresDate.map { Date(timeIntervalSince1970: $0 / 1000) }
        }
        let e = SuiteEntitlement(tier: product.tier, productID: p.productId, sourceBundleID: p.bundleId,
                                 originalTransactionID: p.originalTransactionId,
                                 expiresAt: p.expiresDate.map { Date(timeIntervalSince1970: $0 / 1000) } ?? SuiteEntitlement.neverExpires, willAutoRenew: renews,
                                 graceExpiresAt: grace, environment: env, transactionJWS: transactionJWS, renewalJWS: renewalJWS)
        guard e.isActive(at: now) else { throw SuiteError.expired }
        return e
    }
}
