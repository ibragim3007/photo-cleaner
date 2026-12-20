import SwiftUI

/// Placeholder for modes that are not implemented yet.
struct ComingSoonView: View {
    let mode: AppMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: mode, size: 170)
                .padding(DS.Spacing.xl)
                .dsTile(mode.swatch, radius: DS.Radius.xl)
                .dsAppear(index: 0)

            VStack(spacing: DS.Spacing.xs) {
                Text(mode.title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Coming Soon")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .dsAppear(index: 1)

            Spacer()

            Button("Back to Home") { dismiss() }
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
