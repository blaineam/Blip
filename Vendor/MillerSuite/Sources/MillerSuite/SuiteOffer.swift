import Foundation
import Observation

// Offering the plans to someone who really uses the app (owner, 2026-12-22): "Like the ask for review it should gauge user
// engagement and present it if they are using the app enough." This replaces rule 4 of the 2026-12-19 discoverability note
// ("no pop-ups"); its other rules stand.
//   1. Earned: the first offer follows the first finished result (2026-12-30; it used to wait for three days of use and five
//      results, by when most people had decided). Later ones need days of real use and finished work. Never a launch count or a timer.
//   2. Never to someone who paid, and never while it is unclear whether they did.
//   3. Only at a calm moment the app names, once the result was seen and closed, in the same session, with nothing else on screen.
//      It never covers the result, and it can be closed at once.
//   4. Rare: three times in all, further apart each time. The plans stay in Settings for good.
//   5. Never within a week of the App Store review request, in either direction.
// `SuiteOfferPolicy` decides and is pure; `SuiteOfferCenter` waits for the calm moment. Both are tested.

/// How much use earns an offer: the first finished thing earns the first, `repeats` the later ones.
/// The defaults are for a utility; `game` counts finished rounds, which come faster, so its repeats need more of them.
public struct SuiteOfferRules: Equatable, Sendable {
    /// What has to pass before the next offer once the plans have been on screen.
    public struct Gap: Equatable, Sendable {
        public var days: Int, wins: Int
        public init(days: Int, wins: Int) { self.days = days; self.wins = wins }
    }
    /// Different calendar days on which something was finished, before the first offer.
    public var daysOfUse: Int
    /// Things finished before the first offer: an export, a saved edit, a won round.
    public var wins: Int
    /// One entry for each repeat. When they run out, the app never offers again.
    public var repeats: [Gap]
    /// Quiet days between an offer and a review request.
    public var daysFromReview: Int

    public init(daysOfUse: Int = 1, wins: Int = 1, repeats: [Gap] = [.init(days: 30, wins: 10), .init(days: 90, wins: 10)],
                daysFromReview: Int = 7) {
        self.daysOfUse = max(1, daysOfUse); self.wins = max(1, wins); self.repeats = repeats; self.daysFromReview = max(0, daysFromReview)
    }
    public static let utility = SuiteOfferRules()
    public static let game = SuiteOfferRules(repeats: [.init(days: 30, wins: 20), .init(days: 90, wins: 20)])
}

/// Whether this person already has the paid features.
public enum SuiteOwnership: Equatable, Sendable { case paid, notPaid, unknown }

public struct SuiteOfferPolicy: Sendable {
    /// Why nothing is shown, so a test (or a debug row) can name the rule that held it back.
    public enum Decision: Equatable, Sendable {
        case show
        case alreadyPaid, ownershipUnknown, notEnoughUse, seenRecently, offeredEnough, nearReview
    }

    public let rules: SuiteOfferRules
    private let appID: String
    private let store: SuiteNudgeStore
    private let calendar: Calendar
    private let lastReviewRequest: @Sendable () -> Date?
    private let now: @Sendable () -> Date

    /// `lastReviewRequest` defaults to the date the app's own rating manager keeps, so requests made before this rule existed count too.
    public init(appID: String, rules: SuiteOfferRules = .utility, store: SuiteNudgeStore = SuiteDefaultsNudgeStore(),
                calendar: Calendar = .current, lastReviewRequest: @escaping @Sendable () -> Date? = { SuiteReviewRecord.last() },
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.appID = appID; self.rules = rules; self.store = store; self.calendar = calendar
        self.lastReviewRequest = lastReviewRequest; self.now = now
    }

    private func key(_ name: String) -> String { "suite.offer.\(appID).\(name)" }
    private func date(_ name: String) -> Date? {
        let seconds = store.int(key(name))
        return seconds == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(seconds))
    }
    private func stamp(_ name: String) { store.set(Int(now().timeIntervalSince1970), for: key(name)) }

    public var wins: Int { store.int(key("wins")) }
    public var daysOfUse: Int { store.int(key("days")) }
    /// How often the app has offered on its own. Plans the person opened themselves are not counted.
    public var offers: Int { store.int(key("offers")) }

    /// Something the app is for was finished. Call it from the success path only.
    public func recordWin() {
        store.set(wins + 1, for: key("wins"))
        let c = calendar.dateComponents([.year, .month, .day], from: now())
        let today = (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
        if store.int(key("lastDay")) != today {
            store.set(today, for: key("lastDay"))
            store.set(daysOfUse + 1, for: key("days"))
        }
    }

    /// The plans were on screen, by the person's own tap or by a locked feature. Starts the wait; uses up no offer.
    public func recordSeen() {
        stamp("seenAt")
        store.set(wins, for: key("winsAtSeen"))
    }

    /// The app offered the plans itself.
    public func recordOffer() {
        store.set(offers + 1, for: key("offers"))
        recordSeen()
    }

    public func decision(_ ownership: SuiteOwnership) -> Decision {
        switch ownership { case .paid: return .alreadyPaid; case .unknown: return .ownershipUnknown; case .notPaid: break }
        guard offers <= rules.repeats.count else { return .offeredEnough }
        guard daysOfUse >= rules.daysOfUse, wins >= rules.wins else { return .notEnoughUse }
        if let seen = date("seenAt") {
            // Before the first offer the shortest wait applies: they just looked for themselves.
            let gap = rules.repeats.isEmpty ? SuiteOfferRules.Gap(days: 30, wins: 0) : rules.repeats[max(0, offers - 1)]
            guard days(since: seen) >= gap.days, wins - store.int(key("winsAtSeen")) >= gap.wins else { return .seenRecently }
        }
        if let asked = lastReviewRequest(), days(since: asked) < rules.daysFromReview { return .nearReview }
        return .show
    }

    /// False for a week after the plans were on screen, so the two asks never land together.
    public var mayAskForReview: Bool {
        guard let seen = date("seenAt") else { return true }
        return days(since: seen) >= rules.daysFromReview
    }

    /// Whole days. A clock set back reads as "just now", never as long ago.
    private func days(since past: Date) -> Int { Int(max(0, now().timeIntervalSince(past)) / 86_400) }
}

/// When this app last asked for an App Store review, as the two rating managers the apps use record it.
public enum SuiteReviewRecord {
    static let keys = ["millerkit.rating.lastAttemptDate", "AppStoreRating_LastReviewRequestDate"]
    public static func last(_ defaults: UserDefaults = .standard) -> Date? { keys.compactMap { defaults.object(forKey: $0) as? Date }.max() }
}

/// Holds one app's offer, and its review request when it is given a `SuiteReviewAsk`. The app reports finished work and names its calm
/// moments; the center does the rest.
@MainActor @Observable
public final class SuiteOfferCenter {
    /// Bound to the sheet by `.suiteOffer`.
    public var isPresented = false
    /// Off for screenshots and UI tests.
    @ObservationIgnored public var isEnabled = true
    /// The window the offer belongs in: the one used last. Fixed while the plans are up.
    public private(set) var host: UUID?
    /// Goes up by one for each review request; `.suiteOffer` passes it on to the App Store.
    public private(set) var reviewRequests = 0

    public let policy: SuiteOfferPolicy
    @ObservationIgnored private let ownership: @MainActor () async -> SuiteOwnership
    @ObservationIgnored private let plansLoad: @MainActor () async -> Bool
    @ObservationIgnored private let isBusy: @MainActor () -> Bool
    @ObservationIgnored private let settle: Duration
    @ObservationIgnored private let review: SuiteReviewAsk?
    @ObservationIgnored private var finishedThisSession = false
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// - Parameters:
    ///   - ownership: a fresh answer. Return `.unknown` when the purchase record could not be read.
    ///   - plansLoad: whether the App Store has something to sell, so an empty sheet is never offered.
    ///   - isBusy: true while the app works or something else is on screen.
    ///   - settle: a beat for the closing screen to finish its animation.
    ///   - review: for an app that asks for no App Store review elsewhere.
    public init(policy: SuiteOfferPolicy, settle: Duration = .milliseconds(800), review: SuiteReviewAsk? = nil,
                ownership: @escaping @MainActor () async -> SuiteOwnership,
                plansLoad: @escaping @MainActor () async -> Bool,
                isBusy: @escaping @MainActor () -> Bool) {
        self.policy = policy; self.settle = settle; self.review = review; self.ownership = ownership; self.plansLoad = plansLoad; self.isBusy = isBusy
    }

    /// A window with `.suiteOffer` came to the front.
    func claim(_ id: UUID) {
        if isEnabled { review?.recordLaunch() }
        if !isPresented, host != id { host = id }
    }

    /// Something the app is for was finished.
    public func finishedSomething() {
        guard isEnabled else { return }
        finishedThisSession = true
        policy.recordWin()
        review?.recordSuccess()
    }

    /// The person is between things: back on the first screen, a result closed, a new document not yet started.
    @discardableResult
    public func calmMoment() -> Task<Void, Never>? {
        guard isEnabled, finishedThisSession, !isPresented, pending == nil else { return nil }
        let mayOffer = policy.decision(.notPaid) == .show
        guard mayOffer || review?.decision == .ask else { return nil }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.pending = nil }
            let owns = await self.ownership()
            if mayOffer, self.policy.decision(owns) == .show, await self.plansLoad() {
                guard await self.isStillCalm(), self.policy.decision(.notPaid) == .show else { return }
                self.policy.recordOffer()
                self.isPresented = true
                return
            }
            // Unknown means no App Store record, as in a download from elsewhere: there is no page to review.
            guard owns != .unknown, let review = self.review, review.decision == .ask, self.policy.mayAskForReview,
                  await self.isStillCalm() else { return }
            review.recordAsk()
            self.reviewRequests += 1
        }
        pending = task
        return task
    }

    /// Asked last, because the person may have started something meanwhile.
    private func isStillCalm() async -> Bool {
        try? await Task.sleep(for: settle)
        return !Task.isCancelled && isEnabled && !isPresented && !isBusy()
    }

    /// The person began something: an offer still on its way is dropped.
    public func startedSomething() { pending?.cancel() }

    /// Opens the plans by a tap, from any menu or settings row, in the window used last.
    public func open() { plansOpened(); isPresented = true }

    /// The plans were opened by a tap on a sheet of the app's own.
    public func plansOpened() { startedSomething(); if isEnabled, !isPresented { policy.recordSeen() } }

    /// Ask before requesting a review.
    public var mayAskForReview: Bool { !isPresented && pending == nil && policy.mayAskForReview }
}

#if canImport(StoreKit) && canImport(SwiftUI)
import StoreKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// Whether the app's window is free: in front, no sheet, alert or menu over it, and nobody typing.
@MainActor
public enum SuiteScreen {
    /// The app is the one being used.
    public static var isFront: Bool {
        #if os(macOS)
        return NSApp.isActive
        #elseif os(watchOS)
        return true
        #else
        return UIApplication.shared.applicationState == .active
        #endif
    }

    public static var isClear: Bool {
        #if os(macOS)
        guard isFront, NSApp.modalWindow == nil, let window = NSApp.keyWindow, window.attachedSheet == nil else { return false }
        // A text field usually keeps the focus on a Mac, so recent typing is the sign, not the focus.
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 3
        #elseif os(watchOS)
        return true
        #else
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow,
              let root = window.rootViewController, root.presentedViewController == nil else { return false }
        return !isTyping(window)
        #endif
    }

    #if canImport(UIKit) && !os(watchOS)
    private static func isTyping(_ view: UIView) -> Bool {
        if view.isFirstResponder { return view is any UITextInput }
        return view.subviews.contains(where: isTyping)
    }
    #endif
}

extension SuiteOwnership {
    /// A fresh answer. `alreadyPaid` is the app's own (an earlier buyer, the Suite, a licence); on top of it any purchase made in this app counts,
    /// and an unreadable App Store record is `.unknown`, never a no.
    public static func check(alreadyPaid: Bool) async -> SuiteOwnership {
        if alreadyPaid { return .paid }
        for await result in Transaction.currentEntitlements {
            if case .verified(let bought) = result, bought.revocationDate == nil { return .paid }
        }
        guard case .verified? = try? await AppTransaction.shared else { return .unknown }
        return .notPaid
    }
}

extension SuiteOfferCenter {
    /// The usual wiring: any of `productIDs` on sale, and a clear screen (`screenIsClear` for an app whose panel is always up).
    public convenience init(policy: SuiteOfferPolicy, productIDs: [String], review: SuiteReviewAsk? = nil, isBusy: (@MainActor () -> Bool)? = nil,
                            screenIsClear: (@MainActor () -> Bool)? = nil,
                            ownership: @escaping @MainActor () async -> SuiteOwnership) {
        self.init(policy: policy, review: review, ownership: ownership,
                  plansLoad: { ((try? await Product.products(for: productIDs)) ?? []).isEmpty == false },
                  isBusy: { isBusy?() == true || !(screenIsClear?() ?? SuiteScreen.isClear) })
    }
}

public extension SuiteOfferCenter {
    /// For a plans sheet that closes itself through a binding.
    var presentation: Binding<Bool> { Binding(get: { self.isPresented }, set: { self.isPresented = $0 }) }
}

private struct SuiteOfferHost<Plans: View>: ViewModifier {
    let center: SuiteOfferCenter
    let plans: () -> Plans
    @State private var id = UUID()
    @Environment(\.scenePhase) private var phase
    #if os(macOS)
    @Environment(\.controlActiveState) private var focus
    #endif
    #if os(iOS) || os(macOS) || os(visionOS)
    @Environment(\.requestReview) private var requestReview
    #endif

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { center.isPresented && center.host == id }, set: { center.isPresented = $0 }), content: plans)
            .onAppear { center.claim(id) }
            .onChange(of: phase) { _, now in if now == .active { center.claim(id) } }
            #if os(macOS)
            .onChange(of: focus) { _, now in if now == .key { center.claim(id) } }
            #endif
            #if os(iOS) || os(macOS) || os(visionOS)
            .onChange(of: center.reviewRequests) { if center.host == id { requestReview() } }
            #endif
    }
}

public extension View {
    /// Presents the app's own plans sheet when `center` offers it, and Apple's review prompt when it asks for one. Apply once, on the root screen of a window; with several windows open,
    /// only the one used last shows it.
    func suiteOffer<Plans: View>(_ center: SuiteOfferCenter, @ViewBuilder plans: @escaping () -> Plans) -> some View {
        modifier(SuiteOfferHost(center: center, plans: plans))
    }
}
#endif
