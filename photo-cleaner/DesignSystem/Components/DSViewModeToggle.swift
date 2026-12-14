import SwiftUI

/// Two ways through a mode's photos: a grid to tick, or cards to swipe one by one.
enum DSViewMode: Hashable {
    case grid, swipe
}

/// Compact two-icon switch for the navigation bar: grid ⇄ swipe cards.
/// The active icon sits on a glossy pill of the mode's swatch that glides between them.
struct DSViewModeToggle: View {
    @Binding var mode: DSViewMode
    var swatch: DS.Swatch = .ocean

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            segment(.grid, glyph: .grid, label: "Сетка")
            segment(.swipe, glyph: .cards, label: "Свайпы")
        }
        .padding(2)
        .sensoryFeedback(.selection, trigger: mode)
    }

    private func segment(_ value: DSViewMode, glyph: DSGlyph, label: String) -> some View {
        let isOn = mode == value
        return Button {
            guard !isOn else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { mode = value }
        } label: {
            DSGlyphView(glyph: glyph, size: 18, weight: 0.1, color: isOn ? DS.Palette.textOnColor : DS.Palette.textSecondary)
                .frame(width: 34, height: 30)
                .background {
                    if isOn { indicator }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var indicator: some View {
        Capsule()
            .fill(swatch.gradient)
            .overlay {
                Capsule().fill(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0)], startPoint: .top, endPoint: .center))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1))
            // No glow: the bar's glass clips it to the segment's square bounds.
            .matchedGeometryEffect(id: "indicator", in: namespace)
    }
}

// MARK: - First-time tip

/// One-time bubble under the navigation bar's top-right corner, pointing at the toggle:
/// the grid can be gone through with swipes too. Shown once across all modes.
private struct SwipeModeTipModifier: ViewModifier {
    let isEligible: Bool
    let swatch: DS.Swatch
    let mode: DSViewMode

    @AppStorage("tips.swipeMode.shown") private var wasShown = false
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if isShown {
                    SwipeModeTipBubble(swatch: swatch) { hide() }
                        .padding(.trailing, DS.Spacing.screen)
                        .padding(.top, 2)
                        .transition(.scale(scale: 0.7, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .task(id: isEligible) {
                guard isEligible, !wasShown else { return }
                // Let the screen settle first — the tip is the second thing to notice.
                try? await Task.sleep(for: .seconds(0.9))
                guard !Task.isCancelled, isEligible, !wasShown else { return }
                wasShown = true
                withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { isShown = true }
                try? await Task.sleep(for: .seconds(6))
                hide()
            }
            .onChange(of: mode) { _, _ in hide() }
    }

    private func hide() {
        guard isShown else { return }
        withAnimation(.easeOut(duration: 0.2)) { isShown = false }
    }
}

private struct SwipeModeTipBubble: View {
    let swatch: DS.Swatch
    let onDismiss: () -> Void

    /// The toggle's center sits this far from the bubble's trailing edge.
    private let arrowInset: CGFloat = 30

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .cards, size: 20, weight: 0.1, style: swatch.gradient)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Можно свайпами")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("Влево и вправо — по одному фото")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.s)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .fill(DS.Palette.surface)
                    .overlay(alignment: .topTrailing) {
                        TipArrow()
                            .fill(DS.Palette.surface)
                            .frame(width: 18, height: 8)
                            .offset(x: -(arrowInset - 9), y: -7)
                    }
                    .shadow(color: DS.Palette.shadow, radius: 18, y: 8)
            }
            .padding(.top, 7)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityLabel("Подсказка: фото можно разбирать свайпами, переключатель справа вверху")
    }
}

private struct TipArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.midX - 3, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX + 3, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Points out the grid ⇄ swipe toggle once, the first time a mode with one is ready.
    func swipeModeTip(isEligible: Bool, swatch: DS.Swatch, mode: DSViewMode) -> some View {
        modifier(SwipeModeTipModifier(isEligible: isEligible, swatch: swatch, mode: mode))
    }
}

#Preview {
    @Previewable @State var mode = DSViewMode.grid
    VStack(spacing: 24) {
        DSViewModeToggle(mode: $mode, swatch: .amber)
            .glassEffect(.regular, in: .capsule)
        DSViewModeToggle(mode: $mode, swatch: .lagoon)
            .glassEffect(.regular, in: .capsule)
    }
    .padding()
}
