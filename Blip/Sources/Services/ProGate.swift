//
//  ProGate.swift
//  Blip
//
//  How the Mac models ask "may this run?". Each model that starts a Pro feature (the speed
//  testers, Keep Awake, traceroute, the process killer) holds one of these, so the gate sits
//  at the model's own entry point and not only in the UI. The live gate reads the cached
//  entitlement (`ProCache`) and meters the free speed tests (`SpeedAllowance`); tests inject
//  `.unlocked` or a scratch-defaults gate and never touch the user's preferences.
//

import Foundation

struct ProGate: Sendable {
    var allows: @Sendable (ProFeature) -> Bool
    /// Whether one more run of `kind` is still available today (no side effects).
    var canRun: @Sendable (SpeedAllowance.Kind) -> Bool
    /// Spends one run of `kind`; false when the free allowance is spent. Pro never spends.
    var consume: @Sendable (SpeedAllowance.Kind) -> Bool

    /// The cached entitlement and the allowance counters in standard preferences.
    static let live = ProGate(
        allows: { ProCache.allows($0) },
        canRun: { SpeedAllowance.canRunNow($0) },
        consume: { SpeedAllowance.consumeNow($0) }
    )

    /// Everything allowed and unmetered: for tests of the feature itself.
    static let unlocked = ProGate(allows: { _ in true }, canRun: { _ in true }, consume: { _ in true })

    /// Gate backed by an injected preferences store (the entitlement cache and the counters).
    static func backed(by defaults: UserDefaults) -> ProGate {
        let box = DefaultsBox(defaults)
        return ProGate(
            allows: { ProCache.allows($0, defaults: box.value) },
            canRun: { SpeedAllowance.canRun($0, isPro: ProCache.allows(.speedTests, defaults: box.value), defaults: box.value) },
            consume: { SpeedAllowance.consume($0, isPro: ProCache.allows(.speedTests, defaults: box.value), defaults: box.value) }
        )
    }

    /// The sentence shown wherever the free speed tests run out.
    static var allowanceSpentMessage: String {
        String(localized: "You have used today's 2 free speed tests. Blip Pro removes the limit.")
    }
}
