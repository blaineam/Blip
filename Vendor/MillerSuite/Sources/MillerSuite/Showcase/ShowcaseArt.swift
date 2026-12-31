#if canImport(SwiftUI) && !os(watchOS)
import SwiftUI

// Moving parts an app can build its showcase art from. All of them stand still with Reduce Motion, and none of them says anything
// VoiceOver needs: the paywall hides its art from it.

/// Repeatable random numbers, so a scene looks the same each time it is drawn.
struct SuiteSeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Runs `content` with the seconds since it appeared, or once with 0 when motion is reduced.
public struct SuiteMotion<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.suiteShowcaseStill) private var still
    @State private var start = Date()
    private let fps: Double
    private let content: (Double) -> Content
    public init(fps: Double = 30, @ViewBuilder content: @escaping (Double) -> Content) { self.fps = fps; self.content = content }

    public var body: some View {
        if reduceMotion || still { content(0) } else {
            TimelineView(.animation(minimumInterval: 1 / fps, paused: phase == .background)) { t in content(max(0, t.date.timeIntervalSince(start))) }
        }
    }
}

private struct SuiteShowcaseStillKey: EnvironmentKey { static let defaultValue = false }
public extension EnvironmentValues {
    /// Holds all showcase art still, for screenshots and for themes without motion.
    var suiteShowcaseStill: Bool { get { self[SuiteShowcaseStillKey.self] } set { self[SuiteShowcaseStillKey.self] = newValue } }
}

/// A picture made of layers. Positions and sizes are fractions of the scene, so one description fits a phone, an iPad and a Mac.
public struct SuiteScene: View {
    public enum Move: Sendable {
        case still
        /// Up and down by a fraction of the scene's height.
        case bob(CGFloat, seconds: Double)
        /// Turning back and forth, like something hanging.
        case sway(Double, seconds: Double)
    }
    public struct Layer: Identifiable {
        public let id = UUID()
        var view: AnyViewBox, at: UnitPoint, size: CGFloat, anchor: UnitPoint, angle: Double, move: Move, phase: Double
        /// `size` is the layer's width as a fraction of the scene's shorter side.
        public init(_ view: AnyViewBox, at: UnitPoint, size: CGFloat, angle: Double = 0, move: Move = .still, phase: Double = 0, anchor: UnitPoint = .center) {
            self.view = view; self.at = at; self.size = size; self.angle = angle; self.move = move; self.phase = phase; self.anchor = anchor
        }
    }
    private let background: AnyViewBox
    private let layers: [Layer]
    public init(background: AnyViewBox, layers: [Layer]) { self.background = background; self.layers = layers }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                background.make().frame(width: geo.size.width, height: geo.size.height).clipped()
                ForEach(layers) { layer in
                    SuiteMotion { t in
                        layer.view.make()
                            .frame(width: layer.size * min(geo.size.width, geo.size.height * 1.1))
                            .rotationEffect(.degrees(layer.angle + turn(layer, t)), anchor: layer.anchor)
                            .position(x: geo.size.width * layer.at.x, y: geo.size.height * (layer.at.y + lift(layer, t)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func wave(_ t: Double, _ seconds: Double, _ phase: Double) -> Double { sin((t / max(0.1, seconds) + phase) * 2 * .pi) }
    private func lift(_ l: Layer, _ t: Double) -> CGFloat { if case .bob(let amount, let s) = l.move { amount * wave(t, s, l.phase) } else { 0 } }
    private func turn(_ l: Layer, _ t: Double) -> Double { if case .sway(let degrees, let s) = l.move { degrees * wave(t, s, l.phase) } else { 0 } }
}

/// A short animation from still frames: wings, a flame, a turning reel.
public struct SuiteFlipbook: View {
    private let frames: [Image], fps: Double, pixelated: Bool
    public init(_ frames: [Image], fps: Double = 8, pixelated: Bool = false) { self.frames = frames; self.fps = fps; self.pixelated = pixelated }
    public var body: some View {
        SuiteMotion(fps: fps) { t in
            if !frames.isEmpty { frames[Int(t * fps) % frames.count].resizable().interpolation(pixelated ? .none : .high).scaledToFit() }
        }
    }
}

/// A photo or painting that fills its frame without stretching.
public struct SuiteFill: View {
    private let image: Image, focus: Alignment
    public init(_ image: Image, focus: Alignment = .center) { self.image = image; self.focus = focus }
    public var body: some View {
        Color.clear.overlay(alignment: focus) { image.resizable().scaledToFill() }.clipped()
    }
}

/// Paper falling slowly.
public struct SuiteConfetti: View {
    private struct Piece { var x, y, size, speed, spin: Double; var color, shape: Int }
    private let pieces: [Piece], colors: [Color]
    public init(colors: [Color], count: Int = 40, seed: UInt64 = 1) {
        var r = SuiteSeededRandom(seed)
        self.colors = colors
        pieces = (0..<count).map { _ in
            Piece(x: .random(in: 0...1, using: &r), y: .random(in: 0...1, using: &r), size: .random(in: 4...9, using: &r), speed: .random(in: 0.02...0.055, using: &r),
                  spin: .random(in: -1...1, using: &r), color: Int.random(in: 0..<max(1, colors.count), using: &r), shape: Int.random(in: 0...2, using: &r))
        }
    }
    public var body: some View {
        SuiteMotion { t in
            Canvas { ctx, size in
                guard !colors.isEmpty else { return }
                for p in pieces {
                    let y: Double = (p.y + t * p.speed).truncatingRemainder(dividingBy: 1.08) - 0.04
                    var c = ctx
                    let drift: Double = sin(t * 0.9 + p.y * 9) * 0.012, w = Double(size.width), h = Double(size.height)
                    c.translateBy(x: CGFloat((p.x + drift) * w), y: CGFloat(y * h))
                    c.rotate(by: .radians(p.spin * (3 + t)))
                    let s = p.size, box = CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2)
                    let path = switch p.shape {
                    case 0: Path(roundedRect: box, cornerRadius: 1)
                    case 1: Path(ellipseIn: CGRect(x: -s * 0.35, y: -s * 0.35, width: s * 0.7, height: s * 0.7))
                    default: Path { q in q.move(to: CGPoint(x: -s / 2, y: s * 0.4)); q.addLine(to: CGPoint(x: s / 2, y: s * 0.4)); q.addLine(to: CGPoint(x: 0, y: -s * 0.45)); q.closeSubpath() }
                    }
                    c.fill(path, with: .color(colors[p.color % colors.count]))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One firework, opening and fading, then again after a pause.
public struct SuiteFirework: View {
    private let colors: [Color], rays: Int, every: Double, delay: Double
    public init(colors: [Color], rays: Int = 26, every: Double = 4.5, delay: Double = 0) { self.colors = colors; self.rays = rays; self.every = every; self.delay = delay }
    public var body: some View {
        SuiteMotion { t in
            Canvas { ctx, size in
                guard !colors.isEmpty, rays > 0 else { return }
                // At rest it is drawn open, so it still reads as a firework with Reduce Motion.
                let k: Double = t == 0 ? 0.55 : (t + delay).truncatingRemainder(dividingBy: every) / 2.2
                guard k < 1 else { return }
                let left: Double = 1 - min(1, k * 1.7), open: Double = 1 - left * left * left, alpha: Double = min(1, (1 - k) * 2)
                let midX = Double(size.width) / 2, midY = Double(size.height) / 2, full: Double = min(midX, midY) * 0.92, fall: Double = full * 0.1 * k * k
                for i in 0..<rays {
                    let a: Double = Double(i) / Double(rays) * 2 * Double.pi, len: Double = full * open * (i % 2 == 0 ? 1 : 0.86)
                    let dx: Double = cos(a) * len, dy: Double = sin(a) * len, color = colors[i % colors.count]
                    let tip = CGPoint(x: midX + dx, y: midY + dy + fall), from = CGPoint(x: midX + dx * 0.35, y: midY + dy * 0.35)
                    var line = Path(); line.move(to: from); line.addLine(to: tip)
                    ctx.stroke(line, with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(alpha)]), startPoint: from, endPoint: tip),
                               style: StrokeStyle(lineWidth: max(1.2, full * 0.03), lineCap: .round))
                    let d = max(2.4, full * 0.07)
                    ctx.fill(Path(ellipseIn: CGRect(x: tip.x - d / 2, y: tip.y - d / 2, width: d, height: d)), with: .color(.white.opacity(alpha)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One app's icon for a bundle's picture. `id` is the app's bundle id: it is how a repeat is recognised.
public struct SuiteAppIcon: Identifiable {
    public let id: String
    public let image: Image
    public init(id: String, image: Image) { self.id = id; self.image = image }
}

/// App icons on a slope, for a bundle's picture. No icon is ever drawn twice (owner rule, 2026-12-30): `SuiteIconLayout` drops repeats and
/// makes the icons just large enough that there are never more places than icons. The icons come from the app; this package lists no apps.
public struct SuiteIconWall: View {
    private let icons: [SuiteAppIcon], colors: [Color], side: CGFloat
    /// - Parameters:
    ///   - own: this app's icon, shown in the middle. It may be in `others` too; it is still drawn once.
    ///   - side: the smallest an icon may get.
    public init(own: SuiteAppIcon?, others: [SuiteAppIcon], colors: [Color], side: CGFloat = 34) {
        let all = (own.map { [$0] } ?? []) + others
        let keep = SuiteIconLayout.unique(all.map(\.id))
        icons = keep.map { all[$0] }; self.colors = colors; self.side = side
    }
    var iconIDs: [String] { icons.map(\.id) }
    public var body: some View {
        GeometryReader { geo in
            let plan = SuiteIconLayout.slots(count: icons.count, width: geo.size.width, height: geo.size.height, minSide: side)
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(Array(zip(icons, plan.centers)), id: \.0.id) { icon, at in
                    icon.image.resizable().scaledToFit().frame(width: plan.side, height: plan.side)
                        .clipShape(RoundedRectangle(cornerRadius: plan.side * 0.225, style: .continuous))
                        .rotationEffect(.degrees(SuiteIconLayout.slope)).position(at)
                }
            }
        }
        .clipped().accessibilityHidden(true)
    }
}
#endif
