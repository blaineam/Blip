#if canImport(SwiftUI) && !os(watchOS)
import SwiftUI

/// What one app shows on the showcase paywall: its scene, its features as pictures, and its words. Text is passed in already localized.
public struct SuiteShowcaseContent {
    /// A price on a card. More than one gives each its own button, for example one hour or for good.
    public struct Price {
        public var productID: String, label: String?
        public init(_ productID: String, label: String? = nil) { self.productID = productID; self.label = label }
    }
    /// A paid feature, shown as a picture with a line of text under it.
    public struct Card: Identifiable {
        public let id = UUID()
        public var title: String, detail: String, prices: [Price], artHeight: CGFloat, art: AnyViewBox
        public init(title: String, detail: String, prices: [Price] = [], artHeight: CGFloat = 200, art: AnyViewBox) {
            self.title = title; self.detail = detail; self.prices = prices; self.artHeight = artHeight; self.art = art
        }
    }
    /// Something sold on its own: a theme, a sound, a level.
    public struct Pack: Identifiable {
        public var id: String { productID }
        public var productID: String, title: String, art: AnyViewBox
        /// Already theirs without a purchase, such as the free one they chose.
        public var included: Bool
        public init(productID: String, title: String, included: Bool = false, art: AnyViewBox) {
            self.productID = productID; self.title = title; self.included = included; self.art = art
        }
    }
    public enum Section {
        case card(Card)
        case pair(Card, Card)
        /// A row to swipe through. `aspect` is width over height of each picture.
        case shelf(title: String, detail: String, packs: [Pack], width: CGFloat = 146, aspect: CGFloat = 0.83)
        case grid(title: String, detail: String, packs: [Pack], aspect: CGFloat = 1.28)
    }
    public struct Bundle: Identifiable {
        public var id: SuiteTier { tier }
        public var tier: SuiteTier, title: String, detail: String, art: AnyViewBox
        public init(tier: SuiteTier, title: String, detail: String, art: AnyViewBox) { self.tier = tier; self.title = title; self.detail = detail; self.art = art }
    }

    /// One pack the person may keep at no cost, once. While it can still be used, a second button under the price offers it for whichever
    /// pack is selected, so nobody pays without seeing it. Leave it out once it has been used, and mark that pack's offer as owned.
    public struct FreePick {
        public var note: String, confirmation: String, productIDs: Set<String>
        public var button: (_ productID: String) -> String
        public var claim: @MainActor (_ productID: String) -> Void
        /// - Parameters:
        ///   - note: shown above the packs: "One pack is free. Choose the one you like best."
        ///   - confirmation: asked before it is used up: "You can keep one pack free, once. It can't be changed later."
        ///   - button: "Keep <pack> free".
        public init(productIDs: Set<String>, note: String, confirmation: String, button: @escaping (_ productID: String) -> String,
                    claim: @escaping @MainActor (_ productID: String) -> Void) {
            self.productIDs = productIDs; self.note = note; self.confirmation = confirmation; self.button = button; self.claim = claim
        }
    }

    public var appName: String
    /// Two short lines at most.
    public var headline: String
    public var subheadline: String
    /// Fills the top of the screen, edge to edge. It is drawn in both a tall and a wide frame, so keep what matters near the middle.
    public var hero: AnyViewBox
    public var sections: [Section]
    /// The app's own purchases in the buy panel, best first to last, three at most.
    public var featured: [String]
    /// The one selected when the screen is opened from Settings. Never a bundle.
    public var preselected: String?
    public var bundlesTitle: String?
    public var bundles: [Bundle]
    /// What stays free, said plainly: "Free for everyone: the first three projects."
    public var freeNote: String?
    public var freePick: FreePick?
    public var supportNote: String
    public var termsURL: URL, privacyURL: URL

    public init(appName: String, headline: String, subheadline: String, hero: AnyViewBox, sections: [Section], featured: [String],
                preselected: String? = nil, bundlesTitle: String? = nil, bundles: [Bundle] = [], freeNote: String? = nil, freePick: FreePick? = nil,
                supportNote: String = SuiteCopy.supportNote, termsURL: URL, privacyURL: URL) {
        self.appName = appName; self.headline = headline; self.subheadline = subheadline; self.hero = hero; self.sections = sections
        self.featured = featured; self.preselected = preselected; self.bundlesTitle = bundlesTitle; self.bundles = bundles
        self.freeNote = freeNote; self.freePick = freePick; self.supportNote = supportNote; self.termsURL = termsURL; self.privacyURL = privacyURL
    }
}

/// The app's colors. One theme for an app that is always dark (or light), or one for each appearance.
public struct SuiteShowcaseStyle: Sendable {
    public var light: SuiteTheme, dark: SuiteTheme
    /// A font the app already uses for titles, by its PostScript name. nil uses the theme's `titleDesign`.
    public var titleFontName: String?
    let fixed: ColorScheme?

    public init(light: SuiteTheme, dark: SuiteTheme, titleFontName: String? = nil) {
        self.light = light; self.dark = dark; self.titleFontName = titleFontName; fixed = nil
    }
    /// The same colors in both appearances.
    public init(always scheme: ColorScheme, _ theme: SuiteTheme, titleFontName: String? = nil) {
        light = theme; dark = theme; self.titleFontName = titleFontName; fixed = scheme
    }
    func theme(_ scheme: ColorScheme) -> SuiteTheme { (fixed ?? scheme) == .dark ? dark : light }
}
#endif
