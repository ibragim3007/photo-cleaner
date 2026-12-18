import SwiftUI

/// On a compression progress screen: «Посвайпайте, пока ждёте».
/// Opens the swipe mode right away; the run goes on behind the snackbar.
///
/// Offers the other kind of media than the one being compressed, so nothing
/// the run is working on gets swiped away under it.
struct SwipeWhileWaitingCard: View {
    let mode: AppMode

    var body: some View {
        Button(action: open) {
            HStack(spacing: DS.Spacing.s) {
                ModeIllustration(mode: mode, size: 46)
                    .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Посвайпайте, пока ждёте")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("\(mode.title) — сжатие не прервётся")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(mode.swatch.gradient))
                    .dsGlow(color: mode.swatch.glow.opacity(0.45), radius: 8, y: 3)
            }
            .padding(.leading, DS.Spacing.xs)
            .padding(.trailing, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Сжатие продолжится, пока вы свайпаете")
    }

    private func open() {
        DSHaptics.shared.play(.tap)
        BackgroundJobs.shared.switchTo(mode)
    }
}

#Preview {
    VStack(spacing: DS.Spacing.m) {
        SwipeWhileWaitingCard(mode: .swipePhotos)
        SwipeWhileWaitingCard(mode: .swipeVideos)
    }
    .padding(DS.Spacing.screen)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
