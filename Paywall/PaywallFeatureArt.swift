//
//  PaywallFeatureArt.swift
//  Blip
//
//  The drawn pictures on the plans screen: shapes and symbols only. They show where a card has
//  no picture from the private hand-off (PaywallContent.swift), and in a build without it.
//

#if APPSTORE || os(iOS)
import SwiftUI

private enum Ink {
    static let ground = [Color(red: 0.06, green: 0.13, blue: 0.34), Color(red: 0.03, green: 0.05, blue: 0.13)]
    static let background = LinearGradient(colors: ground, startPoint: .top, endPoint: .bottom)
}

/// A rising, wandering line across the frame, with the area under it.
private struct Wave: Shape {
    var seed: Double
    var level: CGFloat
    var closed = false
    func path(in r: CGRect) -> Path {
        var p = Path()
        let steps = 48
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let rise = min(1, t * 4)
            let wobble = sin(t * 17 + seed) * 0.05 + sin(t * 41 + seed * 2) * 0.025
            let y = r.maxY - r.height * CGFloat(Double(level) * rise + wobble * rise)
            let point = CGPoint(x: r.minX + r.width * CGFloat(t), y: y)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        if closed {
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
        return p
    }
}

private struct Trace: View {
    let seed: Double
    let level: CGFloat
    let color: Color
    var body: some View {
        ZStack {
            Wave(seed: seed, level: level, closed: true).fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            Wave(seed: seed, level: level).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A gauge with a needle, over a live line. The lowest third stays empty for the headline.
struct PaywallHeroArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let d = min(w * 0.66, h * 0.56)
            ZStack {
                Ink.background
                Trace(seed: 1.3, level: 0.55, color: .cyan)
                    .frame(width: w, height: h * 0.36)
                    .position(x: w / 2, y: h * 0.48)
                    .opacity(0.7)
                ZStack {
                    Circle().trim(from: 0, to: 0.75).stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: d * 0.075, lineCap: .round))
                    Circle().trim(from: 0, to: 0.56)
                        .stroke(LinearGradient(colors: [.indigo, .blue, .cyan], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: d * 0.075, lineCap: .round))
                }
                .rotationEffect(.degrees(135))
                .frame(width: d, height: d)
                .shadow(color: .blue.opacity(0.6), radius: 18)
                .position(x: w / 2, y: h * 0.38)
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: d * 0.3, weight: .semibold))
                    .foregroundStyle(.white)
                    .position(x: w / 2, y: h * 0.38)
                chip("cpu", .blue, d).position(x: w / 2 - d * 0.62, y: h * 0.24)
                chip("internaldrive.fill", .green, d).position(x: w / 2 + d * 0.62, y: h * 0.27)
                chip("point.3.connected.trianglepath.dotted", .cyan, d).position(x: w / 2 - d * 0.62, y: h * 0.52)
                chip("speedometer", .purple, d).position(x: w / 2 + d * 0.62, y: h * 0.52)
            }
        }
    }

    private func chip(_ symbol: String, _ tint: Color, _ d: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: d * 0.11, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: d * 0.24, height: d * 0.2)
            .background(RoundedRectangle(cornerRadius: d * 0.06, style: .continuous).fill(Color(red: 0.05, green: 0.09, blue: 0.22)))
            .overlay(RoundedRectangle(cornerRadius: d * 0.06, style: .continuous).strokeBorder(.white.opacity(0.16)))
    }
}

/// Download and upload as two curves.
struct PaywallSpeedArt: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Ink.background
            Trace(seed: 0.4, level: 0.62, color: .cyan).padding(.top, 36)
            Trace(seed: 2.6, level: 0.38, color: .purple).padding(.top, 36)
            HStack(spacing: 18) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.cyan)
                Image(systemName: "arrow.up.circle.fill").foregroundStyle(.purple)
                Image(systemName: "infinity").foregroundStyle(.white)
            }
            .font(.system(size: 28, weight: .bold))
            .padding(16)
        }
    }
}

/// A route from here to there, hop by hop.
struct PaywallRouteArt: View {
    private let points: [CGPoint] = [.init(x: 0.09, y: 0.72), .init(x: 0.25, y: 0.44), .init(x: 0.41, y: 0.60),
                                     .init(x: 0.57, y: 0.30), .init(x: 0.73, y: 0.46), .init(x: 0.90, y: 0.22)]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let at = points.map { CGPoint(x: $0.x * w, y: $0.y * h) }
            ZStack {
                Ink.background
                Path { p in
                    for x in stride(from: CGFloat(10), to: w, by: 18) {
                        for y in stride(from: CGFloat(10), to: h, by: 18) { p.addEllipse(in: CGRect(x: x, y: y, width: 3, height: 3)) }
                    }
                }
                .fill(.blue.opacity(0.28))
                Path { p in
                    p.move(to: at[0])
                    for (a, b) in zip(at, at.dropFirst()) {
                        p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - h * 0.14))
                    }
                }
                .stroke(.cyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ForEach(at.indices, id: \.self) { i in
                    Circle().fill(i == at.count - 1 ? Color.green : Color.indigo)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 16, height: 16)
                        .position(at[i])
                }
            }
        }
    }
}

/// One feature as a large symbol on its own tint.
struct PaywallSymbolArt: View {
    let symbol: String
    let tint: Color
    var body: some View {
        ZStack {
            Ink.background
            RadialGradient(colors: [tint.opacity(0.55), tint.opacity(0)], center: .center, startRadius: 0, endRadius: 110)
            Image(systemName: symbol)
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

/// The same menu bar strip in monochrome and in three colors.
struct PaywallMenuBarArt: View {
    private let colors: [Color] = [.white, .cyan, .pink, .purple]
    var body: some View {
        ZStack {
            Ink.background
            VStack(spacing: 10) {
                ForEach(colors.indices, id: \.self) { row in
                    HStack(spacing: 16) {
                        ForEach(Array(["cpu", "memorychip", "network"].enumerated()), id: \.offset) { i, symbol in
                            HStack(spacing: 6) {
                                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                                Capsule().frame(width: 18 + CGFloat((i + row) % 3) * 8, height: 8)
                            }
                        }
                    }
                    .foregroundStyle(colors[row])
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.black.opacity(0.4)))
                }
            }
        }
    }
}
#endif
