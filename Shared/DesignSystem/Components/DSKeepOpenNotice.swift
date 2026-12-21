import SwiftUI

/// Flat card asking to keep the app open while a long job runs (compressing photos or videos).
///
/// The phone icon has the work spinning inside it, so the card reads as "this is happening
/// right now on your phone". Bump `nudge` to shake the card and outline it in the swatch
/// color — used when the person comes back from the background mid-job.
struct DSKeepOpenNotice: View {
    var title = String(localized: "Keep the app open")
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
        .dsSurface(radius: DS.Radius.l)
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .strokeBorder(swatch.ink, lineWidth: DS.Line.emphasis)
                .opacity(isLit ? 1 : 0)
        }
        .modifier(DSShakeEffect(shakes: shakes))
        .onChange(of: nudge) { _, _ in highlight() }
        .accessibilityElement(children: .combine)
    }

    // MARK: Icon

    private var icon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(swatch.soft)

            DSGlyphView(glyph: .phone, size: 30, weight: 0.075, color: swatch.ink)

            // Work in progress, inside the phone's screen.
            TimelineView(.animation(paused: !isActive || reduceMotion)) { context in
                let turns = context.date.timeIntervalSinceReferenceDate / 1.1
                Circle()
                    .trim(from: 0, to: 0.68)
                    .stroke(swatch.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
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

/// One-line «Не сворачивайте» caption: the quiet form of `DSKeepOpenNotice`, sitting right
/// above the actions where people decide to leave. Bump `nudge` to shake it and tint it
/// in the swatch color for a moment.
struct DSKeepOpenHint: View {
    var message = String(localized: "Keep the app open. The screen won't lock")
    var swatch: DS.Swatch = .ocean
    var nudge = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakes: CGFloat = 0
    @State private var isLit = false

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            DSGlyphView(glyph: .phone, size: 16, weight: 0.08, color: isLit ? swatch.ink : DS.Palette.textSecondary)
                .accessibilityHidden(true)
            Text(message)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(isLit ? swatch.ink : DS.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .modifier(DSShakeEffect(shakes: shakes))
        .onChange(of: nudge) { _, _ in highlight() }
        .accessibilityElement(children: .combine)
    }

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
        DSKeepOpenNotice(message: "Compression only runs while the app is open. The screen won't lock on its own", swatch: .grape, nudge: nudge)
        DSKeepOpenNotice(message: "Compression only runs while the app is open. The screen won't lock on its own", swatch: .sky, isActive: false)
        Button("Nudge") { nudge += 1 }.buttonStyle(.dsSecondary)
    }
    .padding(DS.Spacing.screen)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
