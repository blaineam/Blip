//
//  SuitePlansView.swift
//  Blip
//
//  The screen that sells the Miller Suite plans, and the card on the Pro screen that opens it.
//  All five plans fit on one phone screen; the button, renewal terms, Restore, Redeem offer code
//  and the legal links are pinned underneath. App Store builds only.
//

#if APPSTORE || os(iOS)
import SwiftUI
import StoreKit
#if canImport(MillerSuite)
import MillerSuite
#endif

/// Shown only once the store returned a plan, or something is already owned.
struct SuitePlansEntry: View {
    @ObservedObject private var plans = SuitePlansStore.shared
    @State private var isPresented = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if plans.showsEntry {
            Button { isPresented = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.title3)
                        .foregroundStyle(ProPalette.indigo)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Miller Suite plans").font(.headline)
                        Text("Subscriptions, or one payment for Ultimate Lifetime.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(scheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.8)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ProPalette.indigo.opacity(0.35)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("SuiteEntry")
            .sheet(isPresented: $isPresented) { SuitePlansView() }
        }
    }
}

struct SuitePlansView: View {
    @ObservedObject private var plans = SuitePlansStore.shared
    @ObservedObject private var pro = ProStore.shared
    @State private var selected: SuitePlans.Plan = .ultimateYearly
    @Environment(\.dismiss) private var dismiss

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacyURL = URL(string: "https://wemiller.com/privacy/")!
    private static let subscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "Miller Suite").font(.title2.weight(.heavy))
                    .foregroundStyle(ProPalette.heroGradient)
                Spacer()
                Button("Done") { dismiss() }
                    .accessibilityIdentifier("SuiteDoneButton")
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("One membership unlocks Blip Pro and the paid features in other apps by the same developer.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if plans.isUnlocked {
                        Label("Your membership already unlocks Blip Pro.", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ProPalette.green)
                            .accessibilityIdentifier("SuiteMember")
                        Link("Manage subscriptions", destination: Self.subscriptionsURL)
                            .font(.footnote)
                    }
                    ForEach(plans.listings) { row($0) }
                    // The owner's optional-support note, word for word.
                    Text("Paid features are completely optional. This is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityIdentifier("SuiteSupportNote")
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }

            Divider()
            footer
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 640, idealHeight: 680)
        #endif
        .task {
            await refresh()
            selectAvailable()
        }
        // An offer code or a purchase approved later arrives here.
        .task {
            for await result in Transaction.updates {
                if case .verified(let tx) = result { await tx.finish() }
                await refresh()
            }
        }
    }

    private func refresh() async {
        await plans.refresh()
        await pro.refresh()
    }

    private func selectAvailable() {
        if plans.listings.contains(where: { $0.plan == selected }), plans.canBuy(selected) { return }
        if let first = plans.listings.first(where: { plans.canBuy($0.plan) }) { selected = first.plan }
    }

    private func row(_ listing: SuiteListing) -> some View {
        let owned = plans.ownedIDs.contains(listing.plan.productID)
        let isSelected = selected == listing.plan && plans.canBuy(listing.plan)
        return Button { selected = listing.plan } label: {
            HStack(spacing: 10) {
                Image(systemName: owned ? "checkmark.seal.fill" : isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(owned ? ProPalette.green : isSelected ? ProPalette.blue : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.name(listing.plan)).font(.subheadline.weight(.bold))
                    Text(Self.detail(listing.plan)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: listing.displayPrice).font(.subheadline.weight(.bold))
                    Text(owned ? "Owned" : Self.period(listing.plan)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? ProPalette.blue : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("SuitePlan.\(listing.plan.rawValue)")
    }

    private var footer: some View {
        VStack(spacing: 8) {
            let listing = plans.listings.first { $0.plan == selected }
            if let listing, plans.canBuy(selected) {
                Button {
                    Task { await plans.buy(selected, onChange: { await pro.refresh() }) }
                } label: {
                    Group {
                        if selected.isSubscription { Text("Subscribe") } else { Text("Buy once") }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ProPalette.ctaGradient))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(plans.isWorking)
                .accessibilityIdentifier("SuiteSubscribeButton")
                terms(for: listing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("SuiteRenewalLine")
            }
            if let message = plans.message {
                Text(verbatim: message).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 18) {
                Button("Restore Purchase") { Task { await plans.restore(onChange: { await pro.refresh() }) } }
                    .disabled(plans.isWorking)
                    .accessibilityIdentifier("SuiteRestoreButton")
                #if canImport(MillerSuite)
                if SuiteOfferCode.isSupported {
                    Button("Redeem offer code") { Task { await SuiteOfferCode.present() } }
                        .accessibilityIdentifier("SuiteRedeemButton")
                }
                #endif
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ProPalette.blue)
            HStack(spacing: 14) {
                Link("Terms of Use", destination: Self.termsURL).accessibilityIdentifier("SuiteTermsLink")
                Link("Privacy Policy", destination: Self.privacyURL).accessibilityIdentifier("SuitePrivacyLink")
            }
            .font(.caption)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    /// What App Review 3.1.2(c) wants beside the button: price, renewal and where to cancel.
    private func terms(for listing: SuiteListing) -> Text {
        guard listing.plan.isSubscription else {
            return Text("One payment, no subscription. It does not cancel a subscription you already have; cancel that in your Apple Account settings.")
        }
        #if canImport(MillerSuite)
        return Text(verbatim: SuiteCopy.renewalLine(period: listing.plan.isYearly ? .year : .month,
                                                    trialDays: listing.trialDays, price: listing.displayPrice))
        #else
        return Text(verbatim: listing.displayPrice)
        #endif
    }

    private static func name(_ plan: SuitePlans.Plan) -> LocalizedStringKey {
        switch plan {
        case .suiteMonthly: "Miller Suite Monthly"
        case .suiteYearly: "Miller Suite Yearly"
        case .ultimateMonthly: "Ultimate Monthly"
        case .ultimateYearly: "Ultimate Yearly"
        case .lifetime: "Ultimate Lifetime"
        }
    }

    private static func detail(_ plan: SuitePlans.Plan) -> LocalizedStringKey {
        switch plan {
        case .suiteMonthly, .suiteYearly: "Paid features in every Miller Suite app."
        case .ultimateMonthly, .ultimateYearly: "Every app and game."
        case .lifetime: "One payment. Every app and game, for good."
        }
    }

    private static func period(_ plan: SuitePlans.Plan) -> LocalizedStringKey {
        switch plan {
        case .suiteMonthly, .ultimateMonthly: "per month"
        case .suiteYearly, .ultimateYearly: "per year"
        case .lifetime: "one time"
        }
    }
}
#endif
