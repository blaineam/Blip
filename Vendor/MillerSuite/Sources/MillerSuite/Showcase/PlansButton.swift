#if canImport(SwiftUI)
import SwiftUI

/// The gem, drawn on a 48-point grid. The only place that says what the button looks like.
///
/// The same as SVG, for Android and web (viewBox 0 0 48 48): tile x=0 y=0 width=48 height=48 rx=15 in the app's colors,
/// diagonal; white facets `M14 15L6 23H18Z` .8, `M14 15H24L18 23Z` .6, `M24 15L30 23H18Z` 1, `M24 15H34L30 23Z` .7,
/// `M34 15L42 23H30Z` .5, `M6 23H18L24 41Z` .65, `M18 23H30L24 41Z` .92, `M30 23H42L24 41Z` .45; sparkle
/// `M39 5Q40 10 45 11Q40 12 39 17Q38 12 33 11Q38 10 39 5Z`; paid outline `M14 15H34L42 23L24 41L6 23Z`, stroke only.
enum SuiteGem {
    typealias Facet = (points: [CGPoint], white: Double)

    private static func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    static let outline = [p(14, 15), p(34, 15), p(42, 23), p(24, 41), p(6, 23)]
    static let facets: [Facet] = [
        ([p(14, 15), p(6, 23), p(18, 23)], 0.8), ([p(14, 15), p(24, 15), p(18, 23)], 0.6), ([p(24, 15), p(30, 23), p(18, 23)], 1),
        ([p(24, 15), p(34, 15), p(30, 23)], 0.7), ([p(34, 15), p(42, 23), p(30, 23)], 0.5), ([p(6, 23), p(18, 23), p(24, 41)], 0.65),
        ([p(18, 23), p(30, 23), p(24, 41)], 0.92), ([p(30, 23), p(42, 23), p(24, 41)], 0.45),
    ]

    static func polygon(_ points: [CGPoint], scale: CGFloat) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
        path.closeSubpath()
        return path
    }

    static func sparkle(scale s: CGFloat) -> Path {
        func q(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        var path = Path()
        path.move(to: q(39, 5))
        path.addQuadCurve(to: q(45, 11), control: q(40, 10))
        path.addQuadCurve(to: q(39, 17), control: q(40, 12))
        path.addQuadCurve(to: q(33, 11), control: q(38, 12))
        path.addQuadCurve(to: q(39, 5), control: q(38, 10))
        return path
    }
}

/// One piece of the gem as a shape. Shapes draw everywhere a button can sit; a `Canvas` came out empty in a toolbar.
struct SuiteGemShape: Shape {
    enum Piece { case facet([CGPoint]), sparkle }
    var piece: Piece

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 48
        return switch piece {
        case .facet(let points): SuiteGem.polygon(points, scale: scale)
        case .sparkle: SuiteGem.sparkle(scale: scale)
        }
    }
}

/// The way to the paywall from a screen people see often: a gem on a tile in the app's own colors, which wiggles now and
/// then until the person has paid for anything. After that it is a small gray outline in the same place. No word is shown
/// and no price. The app places it where it covers nothing, and leaves it out when it has nothing to sell.
public struct SuitePlansButton: View {
    private let owned: Bool, still: Bool
    private let title: String?
    private let colors: [Color]
    private let onColor: Color
    private let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var angle: Double = 0

    /// - Parameters:
    ///   - owned: true once the person has paid for anything (one pack counts), or bought the app when it was paid.
    ///   - colors: the colors the screen around it already uses, one or two, adapting to light and dark as they do there.
    ///     The default is the app's accent color.
    ///   - onColor: what is readable on them.
    ///   - compact: kept for callers; the button is always an icon.
    ///   - title: what VoiceOver says, already localized. The default is "Packs and plans".
    ///   - still: true during a game round, a recording or playback: no wiggle then.
    public init(owned: Bool, colors: [Color] = [], onColor: Color = .white, compact: Bool = false, title: String? = nil,
                still: Bool = false, action: @escaping () -> Void) {
        self.owned = owned; self.colors = colors.isEmpty ? [.accentColor] : colors; self.onColor = onColor
        self.title = title; self.still = still; self.action = action
    }

    private var wiggles: Bool { !owned && !still && !reduceMotion && !Self.underTest && scenePhase == .active }

    /// UI tests tap this button, so it holds still under them: any launch argument or variable that says UI testing.
    private static let underTest: Bool = {
        let process = ProcessInfo.processInfo
        return (process.arguments + process.environment.keys).contains {
            let word = $0.lowercased().filter(\.isLetter)
            return word.contains("uitest") || word.contains("xctest")
        }
    }()

    public var body: some View {
        Button(action: action) {
            if owned {
                // A mid gray with a soft shadow reads on light and on dark screens alike, whatever the color scheme says.
                SuiteGemShape(piece: .facet(SuiteGem.outline))
                    .stroke(Color(white: 0.72), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.55), radius: 1.5)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    ForEach(SuiteGem.facets.indices, id: \.self) { i in
                        SuiteGemShape(piece: .facet(SuiteGem.facets[i].points)).fill(onColor.opacity(SuiteGem.facets[i].white))
                    }
                    SuiteGemShape(piece: .facet(SuiteGem.outline)).stroke(onColor, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                    SuiteGemShape(piece: .sparkle).fill(onColor)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .rotationEffect(.degrees(angle))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title ?? SuiteShowcaseCopy.text("plansButton"))
        .accessibilityIdentifier("SuitePlansButton")
        .task(id: wiggles) { await wiggle() }
    }

    /// A short shake, then a long pause.
    private func wiggle() async {
        angle = 0
        guard wiggles else { return }
        var pause = 2.0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(pause))
            pause = 9
            for step in [-10.0, 9, -7, 5, -3, 0] {
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: 0.09)) { angle = step }
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
        angle = 0
    }
}
#endif
