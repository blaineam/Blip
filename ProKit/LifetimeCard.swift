//
//  LifetimeCard.swift
//  Blip
//
//  The Miller Suite's one-time Ultimate Lifetime, shown on the Pro screen as its own card: one
//  payment, no subscription, every app and game. Blip already honours it (ProSuite.swift reads the
//  receipt); this is the part that sells it. The price comes only from StoreKit, and the card stays
//  hidden until the store returns the product, so a build that cannot reach the store (or one whose
//  product is not live yet) simply shows nothing.
//

import SwiftUI
#if APPSTORE || os(iOS)
import StoreKit
#if canImport(MillerSuite)
import MillerSuite
#endif
#endif

/// The facts about the card that need no StoreKit, so tests pin them down anywhere.
enum LifetimeCard {
    static let bundleID = "com.blainemiller.Blip"
    /// `<bundle>.suite.ultimate.lifetime`: the id the shared package sells and recognises.
    static let productID = bundleID + ".suite.ultimate.lifetime"

    /// What the card needs to draw itself: the StoreKit display price, once the store has returned the product.
    struct Offer: Equatable, Sendable { let displayPrice: String }

    /// Hidden until the store returns the product with a price; never a placeholder, never a number from this repo.
    static func offer(displayPrice: String?) -> Offer? {
        guard let price = displayPrice?.trimmingCharacters(in: .whitespacesAndNewlines), !price.isEmpty else { return nil }
        return Offer(displayPrice: price)
    }

    /// True only for the one-time Ultimate Lifetime: not a subscription, so never a monthly or yearly plan.
    static func isLifetime(productID id: String) -> Bool { id == productID }
}

#if APPSTORE || os(iOS)
/// StoreKit facts for the card, behind a protocol so tests drive it without the App Store.
protocol LifetimeFacts: Sendable {
    /// The StoreKit display price of the lifetime product, or nil while the store does not return it.
    func displayPrice() async -> String?
    /// True once a verified purchase of the lifetime is in the entitlements.
    func owned() async -> Bool
    func purchase() async throws -> Bool
}

struct StoreKitLifetimeFacts: LifetimeFacts {
    func displayPrice() async -> String? {
        try? await Product.products(for: [LifetimeCard.productID]).first?.displayPrice
    }
    func owned() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.productID == LifetimeCard.productID, tx.revocationDate == nil { return true }
        }
        return false
    }
    func purchase() async throws -> Bool {
        guard let product = try await Product.products(for: [LifetimeCard.productID]).first else { return false }
        if case .success(.verified(let tx)) = try await product.purchase() {
            await tx.finish()
            return true
        }
        return false
    }
}

@MainActor
final class LifetimeStore: ObservableObject {
    static let shared = LifetimeStore()

    @Published private(set) var offer: LifetimeCard.Offer?
    @Published private(set) var isOwned = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    private let facts: LifetimeFacts

    init(facts: LifetimeFacts = StoreKitLifetimeFacts()) { self.facts = facts }

    /// Reads the product and whether it is already owned. A failed or empty answer leaves the card hidden.
    func refresh() async {
        #if DEBUG
        if UITestMode.isActive { return }   // the hermetic UI-test modes have no App Store
        #endif
        isOwned = await facts.owned()
        offer = LifetimeCard.offer(displayPrice: await facts.displayPrice())
    }

    /// True when the card should be on screen.
    var isVisible: Bool { offer != nil && !isOwned }

    /// Buys the lifetime; `onBought` lets the Pro screen re-read the entitlement, which the Suite provider grants.
    func buy(onBought: @MainActor () async -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            if try await facts.purchase() {
                isOwned = true
                await onBought()
            }
        } catch { message = error.localizedDescription }
    }
}

#if canImport(MillerSuite)
extension LifetimeCard {
    /// The shared package's reading of the product id: Ultimate, one-time, and Blip's own. A lifetime has no subscription
    /// period, so it can never be read as a monthly or yearly plan.
    static var parsesAsUltimateLifetime: Bool {
        guard let id = SuiteProductID.parse(productID) else { return false }
        return id.tier == .ultimate && id.period == .lifetime && id.isLifetime && id.belongs(to: bundleID)
    }
    static func isSubscriptionPeriod(_ id: String) -> Bool {
        guard let p = SuiteProductID.parse(id) else { return false }
        return p.period == .monthly || p.period == .yearly
    }
}
#endif

/// The card itself, in the Pro screen's own look: blue and indigo, no yellow, gold or amber.
struct LifetimeCardView: View {
    @ObservedObject private var lifetime = LifetimeStore.shared
    var onBought: @MainActor () async -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if lifetime.isVisible, let offer = lifetime.offer {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("Ultimate Lifetime").font(.headline.weight(.heavy))
                } icon: {
                    Image(systemName: "infinity").foregroundStyle(ProPalette.indigo)
                }
                Text("One payment. Every app and game, for good.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ProPalette.blue)
                Text(lifetimeNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await lifetime.buy(onBought: onBought) }
                } label: {
                    Text("Buy for \(offer.displayPrice)")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(ProPalette.ctaGradient))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(lifetime.isWorking)
                .accessibilityIdentifier("ProLifetimeBuyButton")
                #if canImport(MillerSuite)
                if SuiteOfferCode.isSupported {
                    Button { Task { await SuiteOfferCode.present() } } label: {
                        Label("Redeem offer code", systemImage: "gift").font(.footnote.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ProLifetimeRedeem")
                }
                #endif
                if let message = lifetime.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.7))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ProPalette.indigo.opacity(0.35), lineWidth: 1)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ProLifetimeCard")
        }
    }

    private var lifetimeNote: LocalizedStringKey {
        "One payment, no subscription and nothing to cancel. It unlocks every app and game in the Miller Suite and Player Won, including ones added later. Gifts arrive as an offer code you can redeem here."
    }
}
#endif
