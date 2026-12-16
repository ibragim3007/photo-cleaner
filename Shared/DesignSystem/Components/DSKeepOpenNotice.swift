import SwiftUI

/// Glass card asking to keep the app open while a long job runs (compressing photos or videos).
///
/// The phone icon has the work spinning inside it, so the card reads as "this is happening
/// right now on your phone". Bump `nudge` to shake the card and light up its border — used when
/// the person comes back from the background mid-job.
struct DSKeepOpenNotice: View {
    var title = "Не сворачивайте приложение"
    let message: String
    var swatch: DS.Swatch = .ocean
    /// Spins the indicator inside the phone; pause it when the job stops.
    var isActive = true
    /// Any change shakes the card and briefly lights its border.
    var nudge = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakes: CGFloat = 0
    @State private var isLit = false

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            icon

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(message)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, DS.Spacing.s)
        .padding(.trailing, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.s)
        .glassEffect(
            .regular.tint(swatch.glow.opacity(isLit ? 0.28 : 0)),
            in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .strokeBorder(swatch.gradient, lineWidth: 2)
                .opacity(isLit ? 1 : 0)
        }
        .shadow(color: swatch.glow.opacity(isLit ? 0.55 : 0), radius: 18, y: 6)
        .modifier(DSShakeEffect(shakes: shakes))
        .onChange(of: nudge) { _, _ in highlight() }
        .accessibilityElement(children: .combine)
    }

    // MARK: Icon

    private var icon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Size.iconBadge * 0.32, style: .continuous)
                .fill(swatch.gradient.opacity(0.14))
            RoundedRectangle(cornerRadius: DS.Size.iconBadge * 0.32, style: .continuous)
                .strokeBorder(swatch.glow.opacity(0.14), lineWidth: 1)

            DSGlyphView(glyph: .phone, size: 30, weight: 0.075, style: swatch.gradient)

            // Work in progress, inside the phone's screen.
            TimelineView(.animation(paused: !isActive || reduceMotion)) { context in
                let turns = context.date.timeIntervalSinceReferenceDate / 1.1
                Circle()
                    .trim(from: 0, to: 0.68)
                    .stroke(swatch.gradient, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 9, height: 9)
                    .rotationEffect(.degrees(isActive && !reduceMotion ? turns.truncatingRemainder(dividingBy: 1) * 360 : -90))
            }
        }
        .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
        .accessibilityHidden(true)
    }

    // MARK: Nudge

    private func highlight() {
        DSHaptics.shared.play(.tap)
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.55)) { shakes += 1 }
        }
        withAnimation(.easeOut(duration: 0.2)) { isLit = true }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation(.easeInOut(duration: 0.8)) { isLit = false }
        }
    }
}

/// Short horizontal "no-no" shake; animate `shakes` by +1 for one shake.
struct DSShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var travel: CGFloat = 7

    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let phase = shakes - shakes.rounded(.down)
        // Three swings that fade out within one shake.
        let x = travel * sin(phase * .pi * 6) * (1 - phase)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

#Preview {
    @Previewable @State var nudge = 0
    VStack(spacing: DS.Spacing.l) {
        DSKeepOpenNotice(message: "Сжатие идёт, только пока приложение открыто. Экран не погаснет сам", swatch: .grape, nudge: nudge)
        DSKeepOpenNotice(message: "Сжатие идёт, только пока приложение открыто. Экран не погаснет сам", swatch: .sky, isActive: false)
        Button("Nudge") { nudge += 1 }.buttonStyle(.dsSecondary)
    }
    .padding(DS.Spacing.screen)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
