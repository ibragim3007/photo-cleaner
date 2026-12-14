import SwiftUI
import Photos
import UIKit

/// Review screen: everything queued for deletion, with one destructive action.
struct DeletionQueueView: View {
    @ObservedObject var viewModel: PhotoViewModel

    /// What the last delete removed — shown instead of «Пусто», with where the photos went.
    @State private var cleaned: (count: Int, bytes: Int64)?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                ForEach(viewModel.deletionQueue, id: \.localIdentifier) { asset in
                    DeletionQueueCell(asset: asset, viewModel: viewModel)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xl)
            .animation(DS.Motion.standard, value: viewModel.deletionQueue.map(\.localIdentifier))
        }
        .overlay {
            if viewModel.deletionQueue.isEmpty, let cleaned {
                DeletionDoneView(count: cleaned.count, bytes: cleaned.bytes)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if viewModel.deletionQueue.isEmpty {
                DSEmptyState(
                    systemName: "checkmark",
                    tint: DS.Palette.Tint.keep,
                    title: "Пусто",
                    message: "Здесь появятся фото, отмеченные к удалению"
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !viewModel.deletionQueue.isEmpty {
                Button {
                    Task { await clean() }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        if viewModel.isCleaning {
                            ProgressView().tint(.white)
                        }
                        Text("Удалить \(viewModel.deletionQueue.count) фото · \(viewModel.spaceToBeFreedFormatted)")
                            .contentTransition(.numericText())
                    }
                }
                .buttonStyle(.dsDestructive)
                .disabled(viewModel.isCleaning)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
            }
        }
        .dsScreenBackground()
        .navigationTitle(cleaned == nil ? "К удалению" : "")
        .navigationBarTitleDisplayMode(.inline)
        .animation(DS.Motion.standard, value: cleaned?.count)
    }

    private func clean() async {
        let count = viewModel.deletionQueue.count
        let bytes = viewModel.deletionQueueBytes
        await viewModel.cleanTrash()
        // Still queued: the system prompt was declined or the delete failed.
        guard viewModel.deletionQueue.isEmpty else { return }
        DSHaptics.shared.play(.delete)
        cleaned = (count, bytes)
    }
}

// MARK: - Done

/// After the queue is deleted. Says plainly that the photos are not gone yet:
/// they sit in «Недавно удалённые» for 30 days, and the space comes back once that album is emptied.
///
///            ┌──────┐
///            │  🗑  │✓
///            └──────┘
///        Удалено 12 фото
///   Это не насовсем: 30 дней…
///
///  ┌─────────────────────────────────┐
///  │ 340 МБ ВЕРНУТСЯ ПОСЛЕ ОЧИСТКИ   │
///  │ Фото › Коллекции › Недавно уд.  │
///  └─────────────────────────────────┘
///  [        Открыть «Фото»  ↗        ]
///  [           Продолжить            ]
private struct DeletionDoneView: View {
    let count: Int
    let bytes: Int64

    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.goHome) private var goHome

    private let swatch = DS.Swatch.grape

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            badge

            VStack(spacing: DS.Spacing.xs) {
                Text("Удалено \(count) фото")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .monospacedDigit()
                Text("Это не насовсем: 30 дней удалённое лежит в «Недавно удалённых» приложения «Фото», и его можно вернуть")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, DS.Spacing.m)

            Spacer()

            VStack(spacing: DS.Spacing.s) {
                pathCard

                Button(action: openPhotos) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text("Открыть «Фото»")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: swatch))
                .accessibilityHint("Открывает приложение «Фото»")

                Button("Продолжить") {
                    DSHaptics.shared.play(.tap)
                    goHome()
                }
                .buttonStyle(.dsSecondary)
                .accessibilityHint("Возвращает на главный экран")
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    /// The same bin as everywhere in the app, with a check: done here, but kept over there.
    private var badge: some View {
        DSGlyphView(glyph: .trash, size: 46, weight: 0.08, color: .white)
            .frame(width: 104, height: 104)
            .dsGlossy(swatch, radius: 34)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(DS.Swatch.keep.gradient))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .shadow(color: DS.Swatch.keep.glow.opacity(0.4), radius: 6, y: 2)
                    .offset(x: 8, y: 8)
            }
            .accessibilityHidden(true)
    }

    private var pathCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(bytes > 0 ? "\(DS.Format.bytes(bytes)) вернутся после очистки" : "Чтобы освободить место сразу")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
                .monospacedDigit()
            RecentlyDeletedPath()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
        .accessibilityElement(children: .combine)
    }

    private func openPhotos() {
        DSHaptics.shared.play(.tap)
        if let url = URL(string: "photos-redirect://") { openURL(url) }
    }
}

private struct DeletionQueueCell: View {
    let asset: PHAsset
    @ObservedObject var viewModel: PhotoViewModel

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)

        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    DS.Palette.surfaceMuted
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
            .overlay(alignment: .topTrailing) {
                Button {
                    viewModel.keepFromQueue(asset)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.black.opacity(0.45)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.85))
                .padding(6)
                .accessibilityLabel("Оставить")
            }
            .animation(.easeOut(duration: 0.2), value: image)
            .task(id: asset.localIdentifier) {
                let side = 240 * displayScale
                image = await viewModel.thumbnail(
                    for: asset,
                    targetSize: CGSize(width: side, height: side),
                    contentMode: .aspectFill
                )
            }
    }
}
