//
//  PlansButton.swift
//  Blip
//
//  The door to the plans screen on the screens people see all the time: the top bar of the
//  iPhone/iPad Overview and the foot of the Mac menu bar panel. The button itself is the shared
//  SuitePlansButton: bright in Blip's blue while nothing is paid for, a small quiet icon
//  afterwards, in the same place. This file holds Blip's rule for which of those shows.
//

import SwiftUI
import MillerSuite

enum PlansButtonStyle: Equatable, Sendable {
    /// The build sells no plans (the Mac direct download and Homebrew cask): no button.
    case hidden
    /// Nothing paid for: a filled button.
    case loud
    /// Paid for, or not known yet: a small icon.
    case quiet

    /// - Parameters:
    ///   - source: why this device holds Blip Pro (own purchase, earlier buyer, Miller Suite,
    ///     Ultimate), or nil. A cached answer counts.
    ///   - resolved: the providers have answered in this launch. Until then nil means "not
    ///     known", which must not flash the loud button at someone who paid.
    static func resolve(source: ProSource?, resolved: Bool, sellsPlans: Bool) -> PlansButtonStyle {
        guard sellsPlans else { return .hidden }
        return source == nil && resolved ? .loud : .quiet
    }
}

struct PlansButton: View {
    @ObservedObject private var pro: ProStore
    private let sellsPlans: Bool

    init(pro: ProStore = .shared, sellsPlans: Bool = !ProBuild.isFreeOnlyBuild) {
        _pro = ObservedObject(wrappedValue: pro)
        self.sellsPlans = sellsPlans
    }

    var style: PlansButtonStyle {
        .resolve(source: pro.source, resolved: pro.isResolved, sellsPlans: sellsPlans)
    }

    var body: some View {
        if style != .hidden {
            // Identifier: "SuitePlansButton", set by the shared view.
            SuitePlansButton(owned: style == .quiet, colors: ProPalette.ctaColors,
                             title: style == .quiet ? String(localized: "Manage plans") : String(localized: "Plans")) {
                NotificationCenter.default.post(name: ProAccess.showSheetNotification, object: nil)
            }
        }
    }
}
