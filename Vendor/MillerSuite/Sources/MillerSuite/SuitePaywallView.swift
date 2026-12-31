#if canImport(SwiftUI) && canImport(StoreKit)
import SwiftUI
import StoreKit

/// Type-erased view slot so apps can hand in artwork or a live preview of their paid features.
public struct AnyViewBox {
    let make: @MainActor () -> AnyView
    public init<V: View>(_ view: @autoclosure @escaping @MainActor () -> V) { make = { AnyView(view()) } }
}

extension SuiteTheme.Design {
    var fontDesign: Font.Design { switch self { case .standard: .default; case .rounded: .rounded; case .serif: .serif; case .monospaced: .monospaced } }
}
extension Color {
    init(suiteHex hex: String) {
        let (r, g, b) = SuiteTheme.rgb(hex) ?? (0, 0, 0)
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

/// Plans offered by one app: its own Miller Suite subscriptions plus an optional one-time lifetime item.
@MainActor @Observable
public final class SuitePaywallModel {
    public enum Kind: Int, Sendable { case monthly, yearly, lifetime }
    public struct Plan: Identifiable {
        public let id: String
        public let tier: SuiteTier?             // nil for the app's own lifetime
        public let kind: Kind
        public let displayPrice: String
        public let price: Decimal
        public let trialDays: Int?
        fileprivate let product: Product
    }

    public private(set) var plans: [Plan] = []
    public private(set) var message: String?
    public private(set) var busy = false
    public private(set) var purchased = false
    public var selected: String?
    public var onPurchased: (@MainActor () async -> Void)?

    private let bundleID: String
    private let family: AppFamily
    private let lifetimeProductID: String?
    private let ownSubscriptionIDs: [String]
    /// What the app's own plans are called in the list, e.g. "Notes": "Notes Monthly", "Notes Yearly".
    public let ownName: String?

    public init(bundleID: String, family: AppFamily, lifetimeProductID: String? = nil,
                ownSubscriptionIDs: [String] = [], ownName: String? = nil) {
        self.bundleID = bundleID; self.family = family; self.lifetimeProductID = lifetimeProductID
        self.ownSubscriptionIDs = ownSubscriptionIDs; self.ownName = ownName
    }

    /// How a Miller Suite product id is listed: its tier and plan kind. Pure, so the lifetime classification is unit-tested
    /// (a lifetime product has no subscription period and must never be read as monthly).
    nonisolated static func suiteShape(of productID: String) -> (tier: SuiteTier, kind: Kind)? {
        guard let id = SuiteProductID.parse(productID) else { return nil }
        switch id.period {
        case .monthly: return (id.tier, .monthly)
        case .yearly: return (id.tier, .yearly)
        case .lifetime: return (id.tier, .lifetime)
        }
    }

    /// Tiers shown, best first; the yearly plan of the first tier is selected by default.
    public func load() async {
        busy = true; defer { busy = false }
        var ids = StoreKitSuiteSource.productIDs(bundleID: bundleID, family: family)
        if let l = lifetimeProductID { ids.append(l) }
        ids.append(contentsOf: ownSubscriptionIDs)
        do {
            // StoreKit can leave a request unanswered; without a limit the screen would wait on it forever.
            let wanted = ids
            let products = try await SuiteDeadline.run(Self.patience) { try await Product.products(for: wanted) }
            var built: [Plan] = []
            for p in products {
                if p.id == lifetimeProductID { built.append(Plan(id: p.id, tier: nil, kind: .lifetime, displayPrice: p.displayPrice, price: p.price, trialDays: nil, product: p)); continue }
                let own = ownSubscriptionIDs.contains(p.id)
                guard own || SuiteProductID.parse(p.id) != nil else { continue }
                // Ultimate Lifetime is a one-time Suite product (no subscription period): its own plan kind, never read as monthly.
                if !own, let shape = Self.suiteShape(of: p.id), shape.kind == .lifetime {
                    built.append(Plan(id: p.id, tier: shape.tier, kind: .lifetime, displayPrice: p.displayPrice, price: p.price, trialDays: nil, product: p)); continue
                }
                let days = (try? await SuiteDeadline.run(Self.patience) { await Self.freeTrialDays(of: p) }) ?? nil
                let yearly = own ? p.subscription?.subscriptionPeriod.unit == .year : SuiteProductID.parse(p.id)?.period == .yearly
                built.append(Plan(id: p.id, tier: own ? nil : SuiteProductID.parse(p.id)?.tier, kind: yearly ? .yearly : .monthly, displayPrice: p.displayPrice, price: p.price, trialDays: days, product: p))
            }
            plans = built.sorted { (($0.tier?.rawValue ?? "~"), $0.kind.rawValue) < (($1.tier?.rawValue ?? "~"), $1.kind.rawValue) }
            if selected == nil { selected = plans.first(where: { $0.kind == .yearly })?.id ?? plans.first?.id }
            message = plans.isEmpty ? "Purchases are not available right now." : nil
        } catch { message = "Could not reach the App Store. Try again later." }
    }

    /// How long one App Store question may take before the screen says it could not reach the store.
    nonisolated static let patience: Duration = .seconds(10)

    /// Length in days of the free trial this person would actually get on `product`, or nil. Every plan with a trial is described the same
    /// way: the offer is read for any period unit (days, weeks, months, years), and it is shown only when the person is still eligible for
    /// it (an introductory offer is used once per subscription group), so the paywall never promises a trial StoreKit will not give.
    static func freeTrialDays(of product: Product) async -> Int? {
        guard let sub = product.subscription, let offer = sub.introductoryOffer, offer.paymentMode == .freeTrial,
              await sub.isEligibleForIntroOffer else { return nil }
        return trialDays(value: offer.period.value, unit: offer.period.unit)
    }

    nonisolated static func trialDays(value: Int, unit: Product.SubscriptionPeriod.Unit) -> Int {
        switch unit {
        case .day: value
        case .week: value * 7
        case .month: value * 30
        case .year: value * 365
        @unknown default: value
        }
    }

    /// "Save N%" for a yearly plan against the same tier's monthly plan, from real StoreKit prices.
    public func savings(for plan: Plan) -> Int? {
        guard plan.kind == .yearly, let m = plans.first(where: { $0.tier == plan.tier && $0.kind == .monthly }) else { return nil }
        return suiteSavingsPercent(monthly: m.price, yearly: plan.price)
    }

    public var selectedPlan: Plan? { plans.first { $0.id == selected } }

    public func buySelected() async {
        guard let plan = selectedPlan else { return }
        busy = true; defer { busy = false }
        do {
            switch try await plan.product.purchase() {
            case .success(let result):
                if case .verified(let tx) = result { await tx.finish(); purchased = true; await onPurchased?() }
                else { message = "The purchase could not be verified." }
            case .pending: message = "The purchase is waiting for approval."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message = "The purchase did not complete." }
    }

    public func restore() async {
        busy = true; defer { busy = false }
        do {
            try await AppStore.sync()
            // Buying the app itself, before it went free, is also a purchase to restore. Only ask Apple again when
            // this device has no readable record of it.
            if case .verified? = try? await AppTransaction.shared {} else { _ = try? await AppTransaction.refresh() }
            await onPurchased?()
            message = "Purchases restored."
        } catch { message = "Could not restore purchases." }
    }
}

/// Themeable Miller Suite paywall: hero, benefit rows with previews, big plan cards, one CTA, restore and legal.
public struct SuitePaywallView: View {
    @State private var model: SuitePaywallModel
    private let content: SuitePaywallContent
    private let theme: SuiteTheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var appeared = false

    public init(model: SuitePaywallModel, content: SuitePaywallContent, theme: SuiteTheme = .neutralDark) {
        _model = State(initialValue: model); self.content = content; self.theme = theme
    }

    private var animated: Bool { theme.motion != .none && !reduceMotion }
    private var accent: LinearGradient { LinearGradient(colors: theme.accent.map(Color.init(suiteHex:)), startPoint: .topLeading, endPoint: .bottomTrailing) }
    private func title(_ size: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: size, weight: w, design: theme.titleDesign.fontDesign) }
    private var body14: Font { .system(.subheadline, design: theme.bodyDesign.fontDesign) }

    public var body: some View {
        GeometryReader { geo in layout(tight: geo.size.height < 760) }
    }

    /// `tight` (short phones such as the SE): smaller rows and headline so the renewal terms still fit on the first screen.
    private func layout(tight: Bool) -> some View {
        ZStack {
            LinearGradient(colors: theme.background.count > 1 ? theme.background.map(Color.init(suiteHex:)) : [Color(suiteHex: theme.background.first ?? "#000000")] * 2,
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            // The close button has its own bar above the scrolling page, so it can never sit on top of a plan.
            VStack(spacing: 0) {
                HStack { Spacer(); Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.hierarchical) }
                    .buttonStyle(.plain).foregroundStyle(Color(suiteHex: theme.textSecondary)).accessibilityLabel("Close").padding(.horizontal, 16).padding(.vertical, 10) }
                ScrollView {
                    let wide = hSize == .regular
                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: 32) { VStack(alignment: .leading, spacing: 24) { hero(compact: false, tight: false); features }.frame(maxWidth: .infinity)
                                VStack(spacing: 16) { plans(tight: false); cta; footer }.frame(maxWidth: 440) }
                        } else {
                            // Phone: a compact header, then what is being bought (plans, subscribe, trial and renewal terms), then the details.
                            VStack(alignment: .leading, spacing: tight ? 10 : 18) { hero(compact: true, tight: tight); plans(tight: tight); features; supportNotes }
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 28).frame(maxWidth: 980).frame(maxWidth: .infinity)
                }
                // Phone: the subscribe button, the renewal and cancel terms, Restore and the legal links are pinned under the scrolling page, so
                // they are on the first screen however many plans are listed (App Review 3.1.2(c)).
                if hSize != .regular { bottomBar(tight: tight) }
            }
        }
        .foregroundStyle(Color(suiteHex: theme.textPrimary))
        .task { await model.load() }
        .onAppear { if animated { withAnimation(.spring(duration: 0.7, bounce: 0.25)) { appeared = true } } else { appeared = true } }
    }

    /// `compact` (phones): no hero picture and a smaller headline, so the plans are on the first screen.
    @ViewBuilder private func hero(compact: Bool, tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 14) {
            if !compact, let h = content.hero {
                h.make().frame(maxWidth: .infinity).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 6))
                    .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius + 6).strokeBorder(Color(suiteHex: theme.surfaceStroke)))
                    .accessibilityHidden(true)
            }
            Text("MILLER SUITE").font(.caption.weight(.heavy)).tracking(2).foregroundStyle(accent)
            Text(content.headline).font(title(tight ? 22 : compact ? 26 : 34)).fixedSize(horizontal: false, vertical: true)
            if !tight { Text(content.covers).font(body14).foregroundStyle(Color(suiteHex: theme.textSecondary)) }
        }
        .opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : 14)
    }

    private var features: some View {
        VStack(spacing: 12) {
            ForEach(content.features) { f in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: f.symbol).font(.title3.weight(.semibold)).foregroundStyle(accent).frame(width: 40, height: 40)
                        .background(Color(suiteHex: theme.surfaceStroke).opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.title).font(title(16, .semibold))
                        Text(f.detail).font(body14).foregroundStyle(Color(suiteHex: theme.textSecondary))
                        if let p = f.preview { p.make().frame(maxWidth: .infinity).frame(height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 12)).padding(.top, 6).accessibilityHidden(true) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14).background(surfaceFill, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(Color(suiteHex: theme.surfaceStroke)))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var surfaceFill: AnyShapeStyle {
        theme.surfaceStyle == .glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(suiteHex: theme.surface))
    }

    private func plans(tight: Bool) -> some View {
        VStack(spacing: tight ? 6 : 12) {
            ForEach(model.plans) { plan in
                let isSel = model.selected == plan.id
                Button {
                    if animated { withAnimation(.spring(duration: 0.35, bounce: 0.3)) { model.selected = plan.id } } else { model.selected = plan.id }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: tight ? 1 : 4) {
                            HStack(spacing: 8) {
                                Text(planTitle(plan)).font(title(17, .semibold))
                                if let s = model.savings(for: plan) {
                                    Text("Save \(s)%").font(.caption.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(accent, in: Capsule()).foregroundStyle(Color(suiteHex: theme.onAccent))
                                }
                            }
                            Text(planSubtitle(plan)).font(body14).foregroundStyle(Color(suiteHex: theme.textSecondary))
                        }
                        Spacer()
                        Text(plan.displayPrice).font(title(20))
                        Image(systemName: isSel ? "checkmark.circle.fill" : "circle").font(.title3)
                            .foregroundStyle(isSel ? AnyShapeStyle(accent) : AnyShapeStyle(Color(suiteHex: theme.textSecondary)))
                    }
                    .padding(.horizontal, 16).padding(.vertical, tight ? 8 : 16).background(surfaceFill, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(isSel ? AnyShapeStyle(accent) : AnyShapeStyle(Color(suiteHex: theme.surfaceStroke)), lineWidth: isSel ? 2.5 : 1))
                    .scaleEffect(isSel && animated ? 1.02 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine).accessibilityAddTraits(isSel ? [.isButton, .isSelected] : .isButton)
            }
            if let m = model.message { Text(m).font(.footnote).foregroundStyle(Color(suiteHex: theme.textSecondary)).multilineTextAlignment(.center) }
        }
    }

    private func planTitle(_ p: SuitePaywallModel.Plan) -> String {
        switch p.kind {
        case .lifetime: p.tier == .ultimate ? "Ultimate Lifetime" : "Lifetime"
        case .monthly, .yearly:
            (p.tier.map { $0 == .suite ? "Suite" : $0 == .playerWon ? "Player Won" : "Ultimate" } ?? (model.ownName ?? "")) + (p.kind == .yearly ? " Yearly" : " Monthly")
        }
    }
    private func planSubtitle(_ p: SuitePaywallModel.Plan) -> String {
        switch p.kind {
        case .lifetime: p.tier == .ultimate ? "One payment. Every app and game, for good." : "One time, yours for good"
        case .yearly: p.trialDays.map { "\($0)-day free trial, then yearly" } ?? "Billed yearly"
        case .monthly: "Billed monthly"
        }
    }

    private var cta: some View {
        VStack(spacing: 10) {
            Button { Task { await model.buySelected() } } label: {
                Text(ctaTitle).font(title(18)).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .foregroundStyle(Color(suiteHex: theme.onAccent)).background(accent, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .shadow(color: Color(suiteHex: theme.accent.first ?? "#000000").opacity(0.4), radius: 14, y: 6)
            }
            .buttonStyle(.plain).disabled(model.busy || model.selectedPlan == nil).opacity(model.busy ? 0.6 : 1)
            if let line = renewalLine {
                Text(line).font(.footnote).foregroundStyle(Color(suiteHex: theme.textSecondary)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("SuiteRenewalLine")
            }
            Button("Restore purchases") { Task { await model.restore() } }.buttonStyle(.plain).font(body14)
                .foregroundStyle(Color(suiteHex: theme.textSecondary)).disabled(model.busy)
            #if os(iOS) || os(macOS) || os(visionOS)
            if SuiteOfferCode.isSupported {
                Button { Task { await SuiteOfferCode.present() } } label: { Label("Redeem offer code", systemImage: "gift") }
                    .buttonStyle(.plain).font(body14).foregroundStyle(Color(suiteHex: theme.textSecondary))
                    .accessibilityIdentifier("SuiteRedeemOfferCode")
            }
            #endif
        }
    }

    /// Trial length, the StoreKit price billed afterwards, automatic renewal and where to cancel (App Review 3.1.2(c)).
    private var renewalLine: String? {
        guard let p = model.selectedPlan, p.kind != .lifetime else { return nil }
        return SuiteCopy.renewalLine(period: p.kind == .yearly ? .year : .month, trialDays: p.trialDays, price: p.displayPrice)
    }

    private var ctaTitle: String {
        guard let p = model.selectedPlan else { return "Unlock" }
        if p.kind == .lifetime { return "Unlock for good" }
        if let d = p.trialDays { return "Try \(d) days free" }
        return "Unlock"
    }

    private var supportNotes: some View {
        VStack(spacing: 10) {
            Text(content.supportNote).font(.footnote).foregroundStyle(Color(suiteHex: theme.textSecondary))
                .accessibilityIdentifier(SuiteCopy.accessibilityID)
            Text(model.selectedPlan?.kind == .lifetime && model.selectedPlan?.tier != nil ? SuiteCopy.lifetimeNote : SuiteCopy.subscriptionOnly)
                .font(.caption).foregroundStyle(Color(suiteHex: theme.textSecondary))
        }
    }

    private var legalLinks: some View {
        HStack(spacing: 18) {
            if let t = content.termsURL { Link("Terms of Use", destination: t) }
            if let p = content.privacyURL { Link("Privacy Policy", destination: p) }
        }.font(.caption)
    }

    /// Wide layouts keep everything in the right-hand column.
    private var footer: some View { VStack(spacing: 10) { supportNotes; legalLinks } }

    private func bottomBar(tight: Bool) -> some View {
        VStack(spacing: tight ? 6 : 8) { cta; legalLinks }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
            .frame(maxWidth: 980).frame(maxWidth: .infinity)
            .background(Color(suiteHex: theme.background.last ?? "#000000").opacity(0.96).shadow(.drop(color: .black.opacity(0.35), radius: 10, y: -4)))
    }
}

private func * (lhs: [Color], rhs: Int) -> [Color] { Array(repeating: lhs[0], count: rhs) }
#endif
