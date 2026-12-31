//
//  BlipPaywallStore.swift
//  Blip
//
//  The plans screen's store. Buying, restoring and unlocking stay in `ProStore` (Blip Pro) and
//  `SuitePlansStore` (Miller Suite and Ultimate); this only shows them to the shared screen.
//

#if APPSTORE || os(iOS)
import Combine
import Foundation
import MillerSuite
import Observation

@MainActor @Observable
final class BlipPaywallStore: SuiteShowcaseStore {
    private var proPrice: String?
    private var source: ProSource?
    private var listings: [SuiteListing] = []
    private var ownedIDs: Set<String> = []
    private var isMember = false
    private var memberPlan: SuiteMemberPlan?
    private var proWorking = false
    private var plansWorking = false
    private var proMessage: String?
    private var plansMessage: String?
    private var restoreMessage: String?

    @ObservationIgnored private let pro: ProStore
    @ObservationIgnored private let plans: SuitePlansStore
    @ObservationIgnored private var watching = Set<AnyCancellable>()

    init(pro: ProStore = .shared, plans: SuitePlansStore = .shared) {
        self.pro = pro
        self.plans = plans
        pro.$price.sink { [weak self] in self?.proPrice = $0 }.store(in: &watching)
        pro.$source.sink { [weak self] in self?.source = $0 }.store(in: &watching)
        pro.$isWorking.sink { [weak self] in self?.proWorking = $0 }.store(in: &watching)
        pro.$message.sink { [weak self] in self?.proMessage = $0 }.store(in: &watching)
        plans.$listings.sink { [weak self] in self?.listings = $0 }.store(in: &watching)
        plans.$ownedIDs.sink { [weak self] in self?.ownedIDs = $0 }.store(in: &watching)
        plans.$isMember.sink { [weak self] in self?.isMember = $0 }.store(in: &watching)
        plans.$memberPlan.sink { [weak self] in self?.memberPlan = $0 }.store(in: &watching)
        plans.$isWorking.sink { [weak self] in self?.plansWorking = $0 }.store(in: &watching)
        plans.$message.sink { [weak self] in self?.plansMessage = $0 }.store(in: &watching)
    }

    /// Something renews until the person cancels it.
    private var hasRunningSubscription: Bool {
        ownedIDs.contains { SuitePlans.Plan(productID: $0)?.isSubscription == true }
            || (isMember && memberPlan?.isLifetime == false)
    }

    var offers: [SuiteShowcaseOffer] {
        var out: [SuiteShowcaseOffer] = []
        // Only what the App Store priced. Owned covers the purchase, earlier buyers, and Suite or Ultimate.
        if let proPrice {
            out.append(SuiteShowcaseOffer(id: ProAccess.productID, name: "Blip Pro", detail: String(localized: "One time"),
                                          displayPrice: proPrice, price: 0, term: .once, owned: source != nil))
        }
        for listing in listings {
            let plan = listing.plan
            let term: SuiteShowcaseOffer.Term = !plan.isSubscription ? .once
                : plan.isYearly ? .yearly(trialDays: listing.trialDays) : .monthly(trialDays: listing.trialDays)
            let name = !plan.isSubscription ? String(localized: "Lifetime")
                : plan.isYearly ? String(localized: "Yearly") : String(localized: "Monthly")
            var offer = SuiteShowcaseOffer(id: plan.productID, name: name, displayPrice: listing.displayPrice, price: listing.price, term: term,
                                           owned: !SuitePlans.canBuy(plan, ownedIDs: ownedIDs, member: isMember, memberPlan: memberPlan),
                                           bundle: plan.isUltimate ? .ultimate : .suite)
            if !plan.isSubscription, hasRunningSubscription {
                offer.terms = String(localized: "One payment. A subscription you already have keeps renewing until you cancel it in your Apple Account settings.")
            }
            out.append(offer)
        }
        return out
    }

    /// Each app sells its own subscriptions, so Ultimate bought here does not replace a plan
    /// that renews through another app. Said wherever such an Ultimate subscription is for sale.
    private var otherSubscriptionNote: String? {
        guard isMember, memberPlan?.isLifetime == false,
              !ownedIDs.contains(where: { SuitePlans.Plan(productID: $0)?.isSubscription == true }),
              offers.contains(where: { !$0.owned && $0.bundle == .ultimate && $0.term != .once })
        else { return nil }
        return String(localized: "Your current subscription was bought in another app. Ultimate here does not replace it: it keeps renewing until you cancel it in your Apple Account settings.")
    }

    var busy: Bool { proWorking || plansWorking }
    var message: String? { restoreMessage ?? proMessage ?? plansMessage ?? otherSubscriptionNote }

    /// The stores outlive the screen; what they last said does not belong to its next visit.
    func forgetMessages() {
        restoreMessage = nil
        pro.message = nil
        plans.message = nil
    }

    func load() async {
        await pro.refresh()
        await pro.loadPrice()
        await plans.refresh()
    }

    func buy(_ id: String) async -> SuiteShowcaseOutcome {
        forgetMessages()
        if id == ProAccess.productID { return Self.outcome(await pro.buy()) }
        guard let plan = SuitePlans.Plan(productID: id) else { return .failed }
        return Self.outcome(await plans.buy(plan, onChange: { [pro] in await pro.refresh() }))
    }

    private static func outcome(_ purchase: SuitePurchaseOutcome?) -> SuiteShowcaseOutcome {
        switch purchase {
        case .purchased: return .bought
        case .pending: return .pending
        case .cancelled: return .cancelled
        case .unverified, .unavailable, nil: return .failed
        }
    }

    /// One App Store sync, which covers Blip Pro and the plans.
    func restore() async {
        forgetMessages()
        await plans.restore(onChange: { [pro] in await pro.refresh() })
        // The plans alone would report "nothing found" to someone who holds Blip Pro.
        if pro.isPro {
            plans.message = nil
            restoreMessage = String(localized: "Purchases restored.")
        }
    }
}
#endif
