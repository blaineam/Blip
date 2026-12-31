#if canImport(StoreKit)
import Foundation
import StoreKit

/// Reads this app's own suite subscriptions from StoreKit 2 and hands back Apple's raw JWS.
/// Everything is verified again by `SuiteVerifier`; nothing here decides access.
public struct StoreKitSuiteSource: SuiteOwnSource {
    private let bundleID: String
    public init(bundleID: String) { self.bundleID = bundleID }

    public func currentTransactions() async -> [SuiteJWSPair] {
        var out: [SuiteJWSPair] = []
        for await result in Transaction.currentEntitlements {
            guard let id = SuiteProductID.parse(result.unsafePayloadValue.productID), id.belongs(to: bundleID) else { continue }
            let tx = result.unsafePayloadValue
            var renewal: String?
            if let product = try? await Product.products(for: [tx.productID]).first,
               let statuses = try? await product.subscription?.status {
                for s in statuses {
                    if case .verified(let t) = s.transaction, t.originalID == tx.originalID { renewal = s.renewalInfo.jwsRepresentation }
                }
            }
            out.append(SuiteJWSPair(transaction: result.jwsRepresentation, renewal: renewal))
        }
        return out
    }

    /// StoreKit drops a refunded purchase from `currentEntitlements`, but its latest transaction carries the revocation.
    public func revokedTransactions() async -> [String] {
        let lifetime = SuiteProductID(bundleID: bundleID, tier: .ultimate, period: .lifetime).string
        guard let latest = await Transaction.latest(for: lifetime), latest.unsafePayloadValue.revocationDate != nil else { return [] }
        return [latest.jwsRepresentation]
    }

    /// Products this app should offer for sale in a paywall.
    public static func productIDs(bundleID: String, family: AppFamily) -> [String] {
        SuiteProductID.sellable(in: family).flatMap { tier -> [String] in
            // Lifetime is sold with Ultimate only.
            let periods: [SuitePeriod] = tier == .ultimate ? [.monthly, .yearly, .lifetime] : [.monthly, .yearly]
            return periods.map { SuiteProductID(bundleID: bundleID, tier: tier, period: $0).string }
        }
    }
}
#endif
