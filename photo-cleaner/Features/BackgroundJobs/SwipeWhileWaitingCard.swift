import SwiftUI

/// On a compression progress screen: «Посвайпайте, пока ждёте».
/// Opens the swipe mode right away; the run goes on behind the snackbar.
///
/// Offers the other kind of media than the one being compressed, so nothing
/// the run is working on gets swiped away under it.
struct SwipeWhileWaitingCard: View {
    let mode: AppMode
    /// What goes on meanwhile is a compression, not dropping Live motion.
    var isCompressing = true

    var body: some View {
        Button(action: open) {
            HStack(spacing: DS.Spacing.s) {
                ModeIllustration(mode: mode, size: 38)
                    .frame(width: 48, height: 48)
                    .dsTile(mode.swatch, radius: DS.Radius.m)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Swipe while you wait")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(isCompressing ? "\(mode.title). Compression keeps going" : "\(mode.title). Removing Live keeps going")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(mode.swatch.onFill)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(mode.swatch.fill))
            }
            .padding(.leading, DS.Spacing.xs)
            .padding(.trailing, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .dsSurface(radius: DS.Radius.l)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityHint(isCompressing ? "Compression keeps running while you swipe" : "Removing Live keeps running while you swipe")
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
