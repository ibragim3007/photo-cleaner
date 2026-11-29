import SwiftUI

/// Placeholder for modes that are not implemented yet.
struct ComingSoonView: View {
    let mode: AppMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: mode, size: 170, showsSparkles: true)
                .padding(DS.Spacing.xl)
                .dsGlossy(mode.swatch, radius: 48)
                .dsAppear(index: 0)

            VStack(spacing: DS.Spacing.xs) {
                Text(mode.title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Скоро")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .dsAppear(index: 1)

            Spacer()

            Button("На главную") { dismiss() }
                .buttonStyle(.dsSecondary)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dsScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { ComingSoonView(mode: .compressVideos) }
}
