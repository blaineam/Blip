//
//  BlipPlansView.swift
//  Blip
//
//  The plans screen: the shared graphic paywall with Blip's pictures, words and store, and the
//  current state underneath. A sheet on iPhone, iPad and the Mac App Store build.
//

#if APPSTORE || os(iOS)
import SwiftUI
import StoreKit
import MillerSuite

struct BlipPlansView: View {
    @State private var store: BlipPaywallStore
    @ObservedObject private var pro: ProStore

    init(pro: ProStore = .shared, plans: SuitePlansStore = .shared) {
        _store = State(initialValue: BlipPaywallStore(pro: pro, plans: plans))
        _pro = ObservedObject(wrappedValue: pro)
    }

    var body: some View {
        VStack(spacing: 0) {
            SuiteShowcaseView(store: store, content: .blip(thanks: Self.thanks(pro.source)), style: .blip,
                              focus: ProAccess.productID)
            accountBar
        }
        .background(Color(red: 0.031, green: 0.071, blue: 0.188).ignoresSafeArea())
        .onAppear { store.forgetMessages() }
        // An offer code or a purchase approved later arrives here.
        .task {
            for await result in Transaction.updates {
                if case .verified(let tx) = result { await tx.finish() }
                await store.load()
            }
        }
    }

    static func thanks(_ source: ProSource?) -> String? {
        switch source {
        case nil: return nil
        case .earlierBuyer: return String(localized: "You bought Blip before it became free, so Blip Pro is yours for good.")
        default: return String(localized: "Blip Pro is unlocked on this device. Thank you.")
        }
    }

    /// A plan bought here or in another app is cancelled in the same place, so the link always shows.
    private var accountBar: some View {
        Link("Manage Subscription", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            .accessibilityIdentifier("ProManageSubscription")
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.75))
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
    }
}
#endif
