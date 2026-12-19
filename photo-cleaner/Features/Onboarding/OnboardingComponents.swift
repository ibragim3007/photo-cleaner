import SwiftUI

// MARK: - Background

/// Plain brand background — no glows, so the content carries the screen.
struct OnboardingBackground: View {
    var body: some View {
        DS.Palette.background
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: - Motion helpers

/// Endless gentle up-and-down hover (with an optional tilt). Off with Reduce Motion.
private struct OnboardingFloatModifier: ViewModifier {
    let amplitude: CGFloat
    let tilt: Double
    let period: Double
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    func body(content: Content) -> some View {
        content
            .offset(y: isUp ? -amplitude : 0)
            .rotationEffect(.degrees(isUp ? tilt : 0))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true).delay(delay)) {
                    isUp = true
                }
            }
    }
}

/// Springy pop-in: scales up from small with a little overshoot.
private struct OnboardingPopModifier: ViewModifier {
    let delay: Double
    var from: CGFloat = 0.4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isVisible || reduceMotion ? 1 : from)
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(delay)) { isVisible = true }
            }
    }
}

extension View {
    func onboardingFloat(amplitude: CGFloat = 8, tilt: Double = 0, period: Double = 5, delay: Double = 0) -> some View {
        modifier(OnboardingFloatModifier(amplitude: amplitude, tilt: tilt, period: period, delay: delay))
    }

    func onboardingPop(delay: Double = 0, from scale: CGFloat = 0.4) -> some View {
        modifier(OnboardingPopModifier(delay: delay, from: scale))
    }
}

/// Scales a fixed-size illustration down to fit the space it gets (small iPhones).
struct OnboardingHero<Content: View>: View {
    let designSize: CGSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let scale = min(1, geo.size.width / designSize.width, geo.size.height / designSize.height)
            content()
                .frame(width: designSize.width, height: designSize.height)
                .scaleEffect(scale)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxHeight: designSize.height)
        .accessibilityHidden(true)
    }
}

// MARK: - Text

/// Screen title with an optional subtitle. Centered at the top of the step by default —
/// the same spot and style as the feature demos' captions, so every step reads alike.
struct OnboardingTitle: View {
    let title: String
    var subtitle: String? = nil
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: DS.Spacing.xs) {
            Text(title)
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .dsFont(DS.Typography.body)
                    .fontWeight(.medium)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small glyph (or SF Symbol) on a soft tinted square + one short line.
struct OnboardingPoint: View {
    let icon: DSGlossyBadge.Icon
    var swatch: DS.Swatch = .ocean
    let text: String

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            OnboardingIconBadge(icon: icon, swatch: swatch, size: 36)
            Text(text)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Flat icon badge for the onboarding illustrations: the swatch's `ink` icon on its `soft` square,
/// or — `filled` — a white icon on a solid swatch circle (the icon's own look).
struct OnboardingIconBadge: View {
    let icon: DSGlossyBadge.Icon
    var swatch: DS.Swatch = .ocean
    var filled = false
    let size: CGFloat

    var body: some View {
        let color = filled ? swatch.onFill : swatch.ink
        iconView(color)
            .frame(width: size, height: size)
            .background {
                if filled {
                    Circle().fill(swatch.fill)
                } else {
                    RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).fill(swatch.soft)
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func iconView(_ color: Color) -> some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * (filled ? 0.44 : 0.42), weight: .bold, design: .rounded))
                .foregroundStyle(color)
        case .glyph(let glyph):
            DSGlyphView(glyph: glyph, size: size * 0.5, weight: 0.12, style: color)
        }
    }
}

extension View {
    /// Where a step's title sits: right under the progress, inset like the demo captions.
    func onboardingHeading() -> some View {
        padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
            .padding(.top, DS.Spacing.l)
    }
}

// MARK: - Footer

/// Bottom call to action: one solid brand button.
struct OnboardingFooter<Secondary: View>: View {
    let title: String
    var swatch: DS.Swatch = .ocean
    var isBusy = false
    let action: () -> Void
    @ViewBuilder var secondary: () -> Secondary

    var body: some View {
        VStack(spacing: DS.Spacing.xs) {
            Button(action: action) {
                ZStack {
                    Text(title).opacity(isBusy ? 0 : 1)
                    if isBusy { ProgressView().tint(swatch.onFill) }
                }
                .contentTransition(.opacity)
                .animation(DS.Motion.standard, value: title)
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: swatch))
            .allowsHitTesting(!isBusy)

            secondary()
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }
}

extension OnboardingFooter where Secondary == EmptyView {
    init(title: String, swatch: DS.Swatch = .ocean, isBusy: Bool = false, action: @escaping () -> Void) {
        self.init(title: title, swatch: swatch, isBusy: isBusy, action: action) { EmptyView() }
    }
}
