#if canImport(SwiftUI)
import SwiftUI

/// The way to the paywall from a screen people see often. Bright until something is owned, then a small quiet icon in the
/// same place. It pulses twice when it appears (never with Reduce Motion) and shows no price. The app places it where it
/// covers nothing, and leaves it out when it has nothing to sell.
public struct SuitePlansButton: View {
    private let owned: Bool, compact: Bool
    private let title: String?
    private let colors: [Color]
    private let onColor: Color
    private let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 starts a pulse, 1 is done and invisible.
    @State private var pulse: CGFloat = 1

    /// - Parameters:
    ///   - owned: true once the person owns any pack or plan, or bought the app when it was paid.
    ///   - colors: the app's brand colors, one or two. No yellow or gold.
    ///   - onColor: what is readable on them.
    ///   - compact: icon only while bright, for a crowded toolbar.
    ///   - title: the words beside the icon and for VoiceOver, already localized. The default is "Packs and plans".
    public init(owned: Bool, colors: [Color], onColor: Color = .white, compact: Bool = false, title: String? = nil, action: @escaping () -> Void) {
        self.owned = owned; self.colors = colors.isEmpty ? [.accentColor] : colors; self.onColor = onColor
        self.compact = compact; self.title = title; self.action = action
    }

    private var label: String { title ?? SuiteShowcaseCopy.text("plansButton") }

    public var body: some View {
        Button(action: action) {
            if owned {
                Image(systemName: "sparkles").font(.body.weight(.semibold)).foregroundStyle(colors[0]).opacity(0.7)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    if !compact { Text(label).lineLimit(1) }
                }
                .font(.subheadline.weight(.bold)).foregroundStyle(onColor)
                .padding(.horizontal, compact ? 0 : 14).frame(minWidth: 44, minHeight: 44)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
                .overlay { Capsule().stroke(colors[0], lineWidth: 2).scaleEffect(1 + 0.3 * pulse).opacity(Double(1 - pulse)).allowsHitTesting(false) }
                .shadow(color: colors[0].opacity(0.45), radius: 10, y: 3)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("SuitePlansButton")
        .task(id: owned) {
            guard !owned, !reduceMotion else { return }
            for _ in 0..<2 {
                try? await Task.sleep(for: .seconds(0.6))
                if Task.isCancelled { return }
                pulse = 0
                try? await Task.sleep(for: .milliseconds(30))
                withAnimation(.easeOut(duration: 1.1)) { pulse = 1 }
                try? await Task.sleep(for: .seconds(1.1))
            }
        }
    }
}
#endif
