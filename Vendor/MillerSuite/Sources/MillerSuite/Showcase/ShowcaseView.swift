#if canImport(SwiftUI) && !os(watchOS)
import SwiftUI

/// The graphic paywall: the app's own scene on top, each paid feature as a picture, and a buy panel that is always in view with the
/// price, the renewal terms, Restore and the legal links (App Review 3.1.2(c)). It sells the app's own purchases first and the bundles last.
///
/// It knows nothing about buying. `store` does that, so an app keeps the store it has.
public struct SuiteShowcaseView: View {
    @State private var store: any SuiteShowcaseStore
    private let content: SuiteShowcaseContent
    private let style: SuiteShowcaseStyle
    private let focus: String?
    private let onBought: (@MainActor (String) -> Void)?

    @State private var choice = SuiteShowcaseSelection()
    @State private var scrolled = false
    @State private var boughtCount = 0
    @State private var claiming: String?
    /// The person's own purchase or restore is running. Loading does not count: Restore stays usable during it.
    @State private var acting = false
    @State private var waited = false
    @State private var attempt = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - focus: the product behind the locked feature the person tapped, so that one is selected.
    ///   - onBought: called with the product id after a purchase. The default closes the screen.
    public init(store: any SuiteShowcaseStore, content: SuiteShowcaseContent, style: SuiteShowcaseStyle, focus: String? = nil,
                onBought: (@MainActor (String) -> Void)? = nil) {
        _store = State(initialValue: store); self.content = content; self.style = style; self.focus = focus; self.onBought = onBought
    }

    private var theme: SuiteTheme { style.theme(scheme) }
    private var ink: Color { Color(suiteHex: theme.textPrimary) }
    private var soft: Color { Color(suiteHex: theme.textSecondary) }
    private var line: Color { Color(suiteHex: theme.surfaceStroke) }
    private var card: Color { Color(suiteHex: theme.surface) }
    private var ground: Color { Color(suiteHex: theme.background.first ?? "#000000") }
    private var accentColors: [Color] { theme.accent.map(Color.init(suiteHex:)) }
    private var accent: LinearGradient { LinearGradient(colors: accentColors, startPoint: .topLeading, endPoint: .bottomTrailing) }
    private var tint: Color { accentColors.first ?? .accentColor }
    private var moves: Bool { theme.motion != .none && !reduceMotion }
    private var roomy: Bool { typeSize.isAccessibilitySize }

    private func title(_ size: CGFloat, _ relative: Font.TextStyle, _ weight: Font.Weight = .bold) -> Font {
        if let name = style.titleFontName { return .custom(name, size: size, relativeTo: relative) }
        return .system(relative, design: theme.titleDesign.fontDesign, weight: weight)
    }
    private func words(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font { .system(style, design: theme.bodyDesign.fontDesign, weight: weight) }

    private var tiles: [SuiteShowcaseOffer] { choice.tiles(offers: store.offers, featured: content.featured, preselected: content.preselected) }
    private var current: SuiteShowcaseOffer? { store.offers.first { $0.id == choice.selected } }
    private func offer(_ id: String) -> SuiteShowcaseOffer? { store.offers.first { $0.id == id } }

    /// Something this screen sells still has no price.
    private var unpriced: Bool {
        let packs = content.sections.flatMap { section -> [SuiteShowcaseContent.Pack] in
            switch section {
            case .shelf(_, _, let packs, _, _): packs
            case .grid(_, _, let packs, _): packs
            default: []
            }
        }
        return store.offers.isEmpty || packs.contains { !$0.included && offer($0.productID) == nil }
            || (!content.bundles.isEmpty && !store.offers.contains { $0.bundle != nil })
    }
    /// The App Store has had its time and prices are still missing: say so and offer to ask again.
    private var stuck: Bool { waited && unpriced }
    private var waiting: Bool { acting || (store.busy && !stuck) }

    private func reload() async {
        waited = false
        let load = Task { await store.load(); settle() }
        // Not awaited: an app's store may never come back.
        try? await Task.sleep(for: .seconds(12))
        if Task.isCancelled { load.cancel() } else { waited = true }
    }

    // MARK: Layout

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            if w >= 700 || (w > h && w >= 560) { wide(w, h, top: geo.safeAreaInsets.top) } else { tall(h, top: geo.safeAreaInsets.top) }
        }
        .background { LinearGradient(colors: theme.background.map(Color.init(suiteHex:)), startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        .foregroundStyle(ink)
        .tint(tint)
        .environment(\.suiteShowcaseStill, theme.motion == .none)
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 1000, minHeight: 560, idealHeight: 720)
        #endif
        #if !os(visionOS)
        .sensoryFeedback(.selection, trigger: choice.selected) { old, new in theme.haptics && old != nil && old != new }
        .sensoryFeedback(.success, trigger: boughtCount) { _, _ in theme.haptics }
        #endif
        .task(id: attempt) { await reload() }
        .onChange(of: store.offers) { settle() }
    }

    private func settle() { choice.settle(offers: store.offers, featured: content.featured, preselected: content.preselected, focus: focus) }

    /// Phones, and narrow windows: the page scrolls behind the buy panel.
    private func tall(_ h: CGFloat, top: CGFloat) -> some View {
        // Large text, or fairly large text on a small phone: the panel would cover the page, so most of it moves into the page.
        let short = roomy || (h < 700 && typeSize >= .xxLarge)
        let share: CGFloat = short ? 0.3 : h < 700 ? 0.42 : 0.5
        return page(hero: min(470, max(short ? 200 : 260, h * share)) + top, top: top, side: 20, bundles: true, inline: short)
            .safeAreaInset(edge: .bottom, spacing: 0) { panel(short: short) }
            .overlay(alignment: .topTrailing) { closeButton.padding(.trailing, 14).padding(.top, 8) }
    }

    /// iPad, Mac, Apple TV and a phone on its side: the pictures on the left, everything about buying on the right.
    private func wide(_ w: CGFloat, _ h: CGFloat, top: CGFloat) -> some View {
        HStack(spacing: 0) {
            page(hero: min(520, max(200, h * 0.58)) + top, top: top, side: w >= 900 ? 32 : 22, bundles: false, inline: false)
            Rectangle().fill(line).frame(width: 1).ignoresSafeArea()
            sidebar.frame(width: min(404, w * 0.46)).background { Color(suiteHex: theme.background.last ?? "#000000").ignoresSafeArea() }
        }
    }

    // MARK: The page

    private func page(hero height: CGFloat, top: CGFloat, side: CGFloat, bundles: Bool, inline: Bool) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                header(height)
                if inline { VStack(spacing: 10) { ForEach(tiles) { tile($0, row: true) }; message; termsLine }.padding(.horizontal, side) }
                if let pick = content.freePick { freePickNote(pick).padding(.horizontal, side) }
                ForEach(Array(content.sections.enumerated()), id: \.offset) { _, s in section(s, side: side).modifier(Reveal(on: moves)) }
                if bundles, !shownBundles.isEmpty { bundleCards.padding(.horizontal, side).modifier(Reveal(on: moves)) }
                VStack(alignment: .leading, spacing: 14) {
                    freeNote
                    Text(content.supportNote).font(words(.caption)).foregroundStyle(soft).accessibilityIdentifier(SuiteCopy.accessibilityID)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, side)
                if inline { links.padding(.horizontal, side) }
            }
            .padding(.bottom, 26)
        }
        .scrollIndicators(.never)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) {
            // The clock stays readable once pictures pass under it. It fills the height, so that ignoring the safe area moves it up behind the clock.
            VStack(spacing: 0) {
                ground.frame(height: top)
                LinearGradient(colors: [ground, ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 14)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top).opacity(scrolled && top > 0 ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityIdentifier("SuiteShowcasePage")
    }

    private func header(_ height: CGFloat) -> some View {
        VStack(spacing: 8) {
            content.hero.make().frame(maxWidth: .infinity).frame(height: height)
                .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.58), .init(color: .clear, location: 0.98)], startPoint: .top, endPoint: .bottom) }
                .modifier(HeroMotion(on: moves))
                .accessibilityHidden(true)
                .background { GeometryReader { g in Color.clear.preference(key: Scrolled.self, value: g.frame(in: .global).minY < -60) } }
                .onPreferenceChange(Scrolled.self) { v in Task { @MainActor in withAnimation(.easeOut(duration: 0.2)) { scrolled = v } } }
            VStack(spacing: 8) {
                Text(content.headline).font(title(34, .largeTitle)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    .shadow(color: ground.opacity(0.7), radius: 9)
                    .accessibilityIdentifier("SuiteShowcaseHeadline")
                Text(content.subheadline).font(words(.callout, .medium)).foregroundStyle(ink.opacity(0.88)).multilineTextAlignment(.center)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, -84)
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder private func section(_ s: SuiteShowcaseContent.Section, side: CGFloat) -> some View {
        switch s {
        case .card(let c): featureCard(c, compact: false).padding(.horizontal, side)
        case .pair(let a, let b):
            let stack = roomy ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            stack { featureCard(a, compact: !roomy); featureCard(b, compact: !roomy) }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, side)
        case .shelf(let t, let d, let packs, let width, let aspect):
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(t, d).padding(.horizontal, side)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) { ForEach(packs) { packButton($0, aspect: aspect).frame(width: roomy ? width * 1.35 : width) } }
                        .scrollTargetLayout().padding(.vertical, 4)
                }
                .contentMargins(.horizontal, side, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.never)
            }
        case .grid(let t, let d, let packs, let aspect):
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(t, d)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: roomy ? 240 : 146), spacing: 12, alignment: .top)], spacing: 14) { ForEach(packs) { packButton($0, aspect: aspect) } }
            }
            .padding(.horizontal, side)
        }
    }

    private func sectionTitle(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(title(23, .title2)).accessibilityAddTraits(.isHeader)
            Text(d).font(words(.subheadline)).foregroundStyle(soft)
        }
        .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
    }

    // MARK: Cards and packs

    @ViewBuilder private func featureCard(_ c: SuiteShowcaseContent.Card, compact: Bool) -> some View {
        let priced = c.prices.compactMap { p in offer(p.productID).map { (label: p.label, offer: $0) } }
        let picked = priced.contains { $0.offer.id == choice.selected }
        let face = VStack(alignment: .leading, spacing: 0) {
            c.art.make().frame(maxWidth: .infinity).frame(height: c.artHeight).clipped().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(c.title).font(title(compact ? 16 : 18, compact ? .callout : .headline))
                    if priced.count == 1, !compact { Spacer(minLength: 0); priceTag(priced[0].offer, label: priced[0].label) }
                }
                Text(c.detail).font(words(compact ? .footnote : .subheadline)).foregroundStyle(soft)
                if priced.count == 1, compact { priceTag(priced[0].offer, label: priced[0].label).padding(.top, 6) }
                if priced.count > 1 {
                    let row = roomy ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    row {
                        ForEach(priced, id: \.offer.id) { p in
                            Button { pick(p.offer.id) } label: { priceTag(p.offer, label: p.label) }.buttonStyle(PressStyle(on: moves)).disabled(p.offer.owned)
                                .accessibilityAddTraits(p.offer.id == choice.selected ? .isSelected : [])
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(compact ? 13 : 16)
            if compact { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card).clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 4, style: .continuous))
        .overlay { outline(picked, radius: theme.cornerRadius + 4) }

        if priced.count == 1 {
            Button { pick(priced[0].offer.id) } label: { face }.buttonStyle(PressStyle(on: moves)).disabled(priced[0].offer.owned)
                .accessibilityElement(children: .combine).accessibilityAddTraits(picked ? .isSelected : [])
        } else if priced.isEmpty { face.accessibilityElement(children: .combine) } else { face }
    }

    private func priceTag(_ o: SuiteShowcaseOffer, label: String?) -> some View {
        let on = o.id == choice.selected
        return Group {
            if o.owned { Label(SuiteShowcaseCopy.text("yours"), systemImage: "checkmark") } else {
                Text([label, o.displayPrice].compactMap { $0 }.joined(separator: "  "))
            }
        }
        .font(words(.footnote, .bold)).lineLimit(1).padding(.horizontal, 11).padding(.vertical, 6)
        .foregroundStyle(on ? Color(suiteHex: theme.onAccent) : ink)
        .background(on ? AnyShapeStyle(accent) : AnyShapeStyle(ink.opacity(0.13)), in: Capsule())
    }

    private func packButton(_ p: SuiteShowcaseContent.Pack, aspect: CGFloat) -> some View {
        let o = offer(p.productID), on = o != nil && o?.id == choice.selected, theirs = p.included || o?.owned == true
        return Button { pick(p.productID) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear.aspectRatio(aspect, contentMode: .fit).overlay { p.art.make() }
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous))
                    .overlay { outline(on, radius: theme.cornerRadius) }
                    .overlay(alignment: .topTrailing) { if on { tick.padding(8) } }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(words(.subheadline, .semibold)).foregroundStyle(ink)
                    if theirs { Label(SuiteShowcaseCopy.text("yours"), systemImage: "checkmark").labelStyle(.titleAndIcon).font(words(.footnote, .semibold)).foregroundStyle(soft) }
                    else if let o { Text(o.displayPrice).font(words(.footnote)).foregroundStyle(soft) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.leading, 2)
            }
        }
        .buttonStyle(PressStyle(on: moves)).disabled(o == nil || theirs)
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("SuitePack.\(p.productID)")
    }

    private func outline(_ on: Bool, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(on ? AnyShapeStyle(accent) : AnyShapeStyle(line), lineWidth: on ? 3 : 1)
    }
    private var tick: some View {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(Color(suiteHex: theme.onAccent)).frame(width: 22, height: 22).background(tint, in: Circle())
            .accessibilityHidden(true)
    }

    // MARK: Bundles

    private var shownBundles: [SuiteShowcaseContent.Bundle] { content.bundles.filter { b in store.offers.contains { $0.bundle == b.tier && !$0.owned } } }

    private var bundleCards: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(content.bundlesTitle ?? SuiteShowcaseCopy.text("more")).font(title(23, .title2)).accessibilityAddTraits(.isHeader).padding(.top, 8)
            let pair = roomy ? [] : Array(shownBundles.prefix(2)), rest = roomy ? shownBundles : Array(shownBundles.dropFirst(2))
            if !pair.isEmpty {
                HStack(alignment: .top, spacing: 12) { ForEach(pair) { bundleCard($0) } }.fixedSize(horizontal: false, vertical: true)
            }
            ForEach(rest) { bundleRow($0) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Under Ultimate only: how much less it is than the two smaller bundles, when this app sells all three.
    @ViewBuilder private func together(_ b: SuiteShowcaseContent.Bundle) -> some View {
        if b.tier == .ultimate, let percent = SuiteShowcaseCopy.savedTogether(store.offers),
           let games = content.bundles.first(where: { $0.tier == .playerWon })?.title, let utilities = content.bundles.first(where: { $0.tier == .suite })?.title {
            Text(SuiteShowcaseCopy.text("apart", games, utilities, percent)).font(words(.caption, .semibold)).padding(.top, 2)
        }
    }

    private func bundleCard(_ b: SuiteShowcaseContent.Bundle) -> some View {
        Button { seePlans(b.tier) } label: {
            VStack(alignment: .leading, spacing: 0) {
                b.art.make().frame(maxWidth: .infinity).frame(height: 128).clipped().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.title).font(title(17, .headline))
                    Text(b.detail).font(words(.caption)).foregroundStyle(soft)
                    together(b)
                    Spacer(minLength: 6)
                    Text(SuiteShowcaseCopy.text("seePlans")).font(words(.footnote, .semibold)).underline()
                }
                .multilineTextAlignment(.leading).padding(13)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(card)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 4, style: .continuous)).overlay { outline(choice.bundle == b.tier, radius: theme.cornerRadius + 4) }
        }
        .buttonStyle(PressStyle(on: moves)).accessibilityElement(children: .combine).accessibilityAddTraits(choice.bundle == b.tier ? .isSelected : [])
        .accessibilityIdentifier("SuiteBundle.\(b.tier.rawValue)")
    }

    private func bundleRow(_ b: SuiteShowcaseContent.Bundle) -> some View {
        Button { seePlans(b.tier) } label: {
            HStack(spacing: 12) {
                b.art.make().frame(width: 92).frame(maxHeight: .infinity).clipped().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.title).font(words(.subheadline, .semibold))
                    Text(b.detail).font(words(.caption)).foregroundStyle(soft)
                    together(b)
                }
                .multilineTextAlignment(.leading).padding(.vertical, 12)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(soft).padding(.trailing, 14).accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true).frame(minHeight: 60).background(card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay { outline(choice.bundle == b.tier, radius: 16) }
        }
        .buttonStyle(PressStyle(on: moves)).accessibilityElement(children: .combine).accessibilityAddTraits(choice.bundle == b.tier ? .isSelected : [])
        .accessibilityIdentifier("SuiteBundle.\(b.tier.rawValue)")
    }

    // MARK: Buying

    /// Phone. When the text is very large, `short` keeps only the button here, with its price, and leaves the rest to the page, right under the
    /// headline: a panel with everything in it would cover the page.
    private func panel(short: Bool) -> some View {
        VStack(spacing: 10) {
            bundleHeader
            if !short {
                if tiles.count > 0 { HStack(spacing: 8) { ForEach(tiles) { tile($0, row: false) } }.fixedSize(horizontal: false, vertical: true) }
                message
            }
            buyButton
            freePickButton
            if !short { termsLine; links }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 2)
        .frame(maxWidth: 640).frame(maxWidth: .infinity)
        .background {
            ground.ignoresSafeArea()
                .overlay(alignment: .top) { LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom).frame(height: 28).offset(y: -28).allowsHitTesting(false) }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.appName).font(title(24, .title2))
                    Text(SuiteShowcaseCopy.text("choose")).font(words(.subheadline)).foregroundStyle(soft)
                }
                Spacer(); closeButton
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    bundleHeader
                    ForEach(tiles) { tile($0, row: true) }
                    message
                    if !shownBundles.isEmpty {
                        Text(content.bundlesTitle ?? SuiteShowcaseCopy.text("more")).font(title(17, .headline)).accessibilityAddTraits(.isHeader).padding(.top, 12)
                        ForEach(shownBundles) { bundleRow($0) }
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            VStack(spacing: 11) { buyButton; freePickButton; termsLine; links }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
        }
    }

    @ViewBuilder private var bundleHeader: some View {
        if let tier = choice.bundle {
            HStack(alignment: .firstTextBaseline) {
                Text(content.bundles.first { $0.tier == tier }?.title ?? "").font(words(.subheadline, .bold))
                Spacer()
                if store.offers.contains(where: { $0.bundle == nil && !$0.owned }) {
                    Button { change { choice.leaveBundle(offers: store.offers, featured: content.featured, preselected: content.preselected) } } label: {
                        Text(SuiteShowcaseCopy.text("back", content.appName)).font(words(.footnote, .semibold)).underline().frame(minHeight: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("SuiteShowcaseBack")
                }
            }
        }
    }

    private func tile(_ o: SuiteShowcaseOffer, row: Bool) -> some View {
        let on = o.id == choice.selected, small = SuiteShowcaseCopy.detail(o, among: store.offers)
        return Button { pick(o.id) } label: {
            Group {
                if row {
                    HStack(spacing: 12) {
                        let price = Text(o.displayPrice).font(title(20, .title3)).lineLimit(1).minimumScaleFactor(0.5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.name).font(title(17, .headline))
                            if roomy { price }
                            Text(small).font(words(.footnote)).foregroundStyle(on ? ink : soft)
                        }
                        Spacer(minLength: 8)
                        if !roomy { price }
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? AnyShapeStyle(accent) : AnyShapeStyle(soft))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 13)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(o.name).font(words(.footnote, .semibold)).padding(.trailing, on ? 20 : 0)
                        Text(o.displayPrice).font(title(20, .title3))
                        Text(small).font(words(.caption2, .medium)).foregroundStyle(on ? ink : soft)
                    }
                    .lineLimit(2).minimumScaleFactor(0.75).padding(.horizontal, 11).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent).padding(8) } }
                }
            }
            .multilineTextAlignment(.leading).foregroundStyle(ink)
            .background(on ? AnyShapeStyle(LinearGradient(colors: accentColors.map { $0.opacity(0.2) }, startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(.clear))
            .background(card).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? AnyShapeStyle(accent) : AnyShapeStyle(line), lineWidth: on ? 2.5 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(on: moves))
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("SuiteOffer.\(o.id)")
    }

    private var buyButton: some View {
        let retry = stuck && current == nil
        return Button {
            if retry { attempt += 1; return }
            guard let id = current?.id else { return }
            Task {
                acting = true
                let outcome = await store.buy(id)
                acting = false
                if outcome == .bought { boughtCount += 1; if let onBought { onBought(id) } else { dismiss() } }
            }
        } label: {
            ZStack {
                Text(retry ? SuiteShowcaseCopy.text("tryAgain") : buyTitle).opacity(waiting ? 0 : 1)
                if waiting { ProgressView().tint(Color(suiteHex: theme.onAccent)) }
            }
            .font(title(17, .headline)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center).foregroundStyle(Color(suiteHex: theme.onAccent))
            .padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 52)
            .background(accent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .shadow(color: tint.opacity(current == nil && !retry ? 0 : 0.4), radius: 12, y: 5)
        }
        .buttonStyle(PressStyle(on: moves)).disabled(waiting || (current == nil && !retry)).opacity(current == nil && !retry ? 0.5 : 1)
        .accessibilityIdentifier("SuiteShowcaseBuy")
    }

    // MARK: The free pick

    private func freePickNote(_ pick: SuiteShowcaseContent.FreePick) -> some View {
        Label { Text(pick.note).foregroundStyle(ink) } icon: { Image(systemName: "gift.fill").foregroundStyle(tint) }
            .font(words(.subheadline, .semibold)).padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(line, lineWidth: 1) }
            .accessibilityElement(children: .combine).accessibilityIdentifier("SuiteShowcaseFreePickNote")
    }

    @ViewBuilder private var freePickButton: some View {
        if let pick = content.freePick, let id = current?.id, pick.productIDs.contains(id) {
            Button { claiming = id } label: {
                Text(pick.button(id)).font(words(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.center).foregroundStyle(ink)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44)
                    .overlay { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(ink.opacity(0.35), lineWidth: 1.5) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(on: moves)).disabled(acting).accessibilityIdentifier("SuiteShowcaseFreePick")
            .confirmationDialog(pick.button(id), isPresented: Binding(get: { claiming != nil }, set: { if !$0 { claiming = nil } }), titleVisibility: .visible) {
                Button(pick.button(id)) { if let c = claiming { pick.claim(c); boughtCount += 1 }; claiming = nil }.accessibilityIdentifier("SuiteShowcaseFreePickConfirm")
            } message: { Text(pick.confirmation) }
        }
    }

    private var buyTitle: String {
        if let current { return SuiteShowcaseCopy.button(current) }
        return !store.offers.isEmpty && store.offers.allSatisfy(\.owned) ? SuiteShowcaseCopy.text("allYours") : " "
    }

    @ViewBuilder private var termsLine: some View {
        if let current {
            Text(SuiteShowcaseCopy.terms(current)).font(words(.caption)).foregroundStyle(soft).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("SuiteRenewalLine")
        }
    }

    @ViewBuilder private var message: some View {
        if let m = stuck ? SuiteShowcaseCopy.text("slow") : store.message {
            VStack(spacing: 4) {
                Text(m).font(words(.footnote)).foregroundStyle(soft).multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityIdentifier("SuiteShowcaseMessage")
                // With nothing to buy the main button asks again; otherwise the question is asked from here.
                if stuck, current != nil {
                    Button { attempt += 1 } label: { Text(SuiteShowcaseCopy.text("tryAgain")).font(words(.footnote, .semibold)).underline().frame(minHeight: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityIdentifier("SuiteShowcaseRetry")
                }
            }
        }
    }

    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { restoreLink; Spacer(minLength: 0); redeemLink; legalLinks }
            VStack(spacing: 0) {
                HStack(spacing: 0) { restoreLink; redeemLink }
                HStack(spacing: 0) { termsLink; privacyLink }
            }
            VStack(spacing: 0) { restoreLink; redeemLink; termsLink; privacyLink }
        }
        .font(words(.caption, .medium)).foregroundStyle(ink).tint(ink).buttonStyle(.plain)
    }

    private var restoreLink: some View {
        Button { Task { acting = true; await store.restore(); acting = false; settle() } } label: { linkLabel("restore") }.disabled(acting)
            .accessibilityLabel(SuiteShowcaseCopy.text("restoreLong")).accessibilityIdentifier("SuiteShowcaseRestore")
    }
    @ViewBuilder private var redeemLink: some View {
        #if canImport(StoreKit) && (os(iOS) || os(macOS) || os(visionOS))
        if SuiteOfferCode.isSupported {
            Button { Task { await SuiteOfferCode.present() } } label: { linkLabel("redeem") }.accessibilityIdentifier("SuiteRedeemOfferCode")
        }
        #endif
    }
    @ViewBuilder private var legalLinks: some View { Spacer(minLength: 0); termsLink; Spacer(minLength: 0); privacyLink }
    private var termsLink: some View {
        Link(destination: content.termsURL) { linkLabel("terms") }.accessibilityLabel(SuiteShowcaseCopy.text("termsLong")).accessibilityIdentifier("SuiteShowcaseTerms")
    }
    private var privacyLink: some View {
        Link(destination: content.privacyURL) { linkLabel("privacy") }.accessibilityLabel(SuiteShowcaseCopy.text("privacyLong")).accessibilityIdentifier("SuiteShowcasePrivacy")
    }
    /// The whole space around the word can be tapped, not only its letters.
    private func linkLabel(_ key: String) -> some View {
        Text(SuiteShowcaseCopy.text(key)).lineLimit(1).padding(.horizontal, 5).frame(minHeight: 36).contentShape(Rectangle())
    }

    @ViewBuilder private var freeNote: some View {
        if let note = content.freeNote {
            Label { Text(note).foregroundStyle(ink) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(tint) }
                .font(words(.footnote, .medium)).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).accessibilityIdentifier("SuiteShowcaseFree")
        }
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(ink).frame(width: 34, height: 34)
                .background(ground.opacity(0.55), in: Circle()).background(.ultraThinMaterial, in: Circle()).frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(SuiteShowcaseCopy.text("close")).accessibilityIdentifier("SuiteShowcaseClose")
        #if !os(tvOS)
        .keyboardShortcut(.cancelAction)
        #endif
    }

    private func change(_ act: () -> Void) { if moves { withAnimation(.spring(duration: 0.35, bounce: 0.2)) { act() } } else { act() } }
    private func pick(_ id: String) { change { choice.pick(id, offers: store.offers) } }
    private func seePlans(_ tier: SuiteTier) { change { choice.show(bundle: tier, offers: store.offers) } }
}

private struct Scrolled: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Moves the scene a little slower than the page, and stretches it when the page is pulled down.
private struct HeroMotion: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.visualEffect { view, proxy in
                let y = proxy.frame(in: .scrollView).minY
                return view.scaleEffect(y > 0 ? 1 + y / max(1, proxy.size.height) : 1, anchor: .bottom).offset(y: y < 0 ? -y * 0.3 : 0)
            }
        } else { content }
    }
}

/// Cards settle into place as they come up from behind the buy panel.
private struct Reveal: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.scrollTransition(.animated(.easeOut(duration: 0.35)).threshold(.visible(0.05)), axis: .vertical) { view, phase in
                view.opacity(phase == .bottomTrailing ? 0.35 : 1).scaleEffect(phase == .bottomTrailing ? 0.96 : 1)
            }
        } else { content }
    }
}

private struct PressStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(on && configuration.isPressed ? 0.98 : 1).opacity(configuration.isPressed ? 0.88 : 1).animation(on ? .easeOut(duration: 0.15) : nil, value: configuration.isPressed)
    }
}
#endif
