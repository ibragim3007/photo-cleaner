import SwiftUI
import Photos
import UIKit

/// "Свайп фото": swipe left to queue for deletion, right to keep,
/// up to keep and add to «Лучшие моменты», down to queue for compression.
/// Cards can also be shared or put in any album.
struct PhotoSwipeScreen: View {
    @StateObject private var viewModel = PhotoViewModel()
    @State private var newAlbumAsset: PHAsset?
    @State private var newAlbumTitle = ""
    @State private var compressModel: PhotoCompressViewModel?
    @State private var showsCompress = false
    @Environment(\.displayScale) private var displayScale

    private var isRunningInPreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    var body: some View {
        Group {
            if isRunningInPreviews {
                PreviewDeckHost()
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { background }
        .navigationBarTitleDisplayMode(.inline)
        // Card swipes must never pop the screen; the back button still works.
        .disablesSwipeBack()
        .toolbar {
            if !isRunningInPreviews, viewModel.authorization.isGranted, !viewModel.assets.isEmpty {
                ToolbarItem(placement: .principal) { progressHeader }
                if !viewModel.compressQueue.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { compressButton }
                }
                ToolbarItem(placement: .topBarTrailing) { trashButton }
            }
        }
        .navigationDestination(isPresented: $showsCompress) {
            if let compressModel {
                PhotoCompressFlowScreen(viewModel: compressModel)
            }
        }
        .onChange(of: showsCompress) { _, isShown in
            guard !isShown, let model = compressModel else { return }
            viewModel.absorb(model)
            compressModel = nil
        }
        .dsToast($viewModel.toast)
        .swipeGuide(.photos, isEligible: !isRunningInPreviews && viewModel.authorization.isGranted && viewModel.hasMoreCards)
        .alert("Новый альбом", isPresented: isCreatingAlbum) {
            TextField("Название", text: $newAlbumTitle)
            Button("Создать") { createAlbum() }
            Button("Отмена", role: .cancel) { newAlbumTitle = "" }
        } message: {
            Text("Фото сразу окажется в нём")
        }
        .task {
            guard !isRunningInPreviews else { return }
            await viewModel.onAppear()
        }
    }

    /// While the deck is up, its own full-screen mesh covers everything — skip the aurora
    /// behind it, whose 90pt blur the GPU would otherwise keep recompositing.
    @ViewBuilder
    private var background: some View {
        let showsDeck = isRunningInPreviews || (viewModel.authorization.isGranted && viewModel.hasMoreCards)
        if showsDeck {
            DS.Palette.background.ignoresSafeArea()
        } else {
            DSAuroraBackground()
        }
    }

    private var isCreatingAlbum: Binding<Bool> {
        Binding(
            get: { newAlbumAsset != nil },
            set: { if !$0 { newAlbumAsset = nil } }
        )
    }

    private func createAlbum() {
        let title = newAlbumTitle
        newAlbumTitle = ""
        guard let asset = newAlbumAsset else { return }
        DSHaptics.shared.play(.save)
        Task { await viewModel.createAlbum(named: title, with: asset) }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.authorization {
        case .notDetermined:
            ProgressView()

        case .denied, .restricted:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: DS.Palette.accent,
                title: "Нужен доступ к фото",
                message: "Разрешите доступ в настройках, чтобы начать чистку"
            ) {
                Button("Открыть настройки", action: viewModel.openSettings)
                    .buttonStyle(.dsPrimary)
            }

        case .authorized, .limited:
            if viewModel.hasMoreCards {
                SwipeDeck(
                    items: viewModel.remainingAssets.prefix(4).map(AssetItem.init),
                    load: { item, size in
                        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
                        return await viewModel.cardContent(for: item.asset, targetSize: pixels)
                    },
                    onSwipe: { item, direction in
                        switch direction {
                        case .left: viewModel.swipeLeftDelete(item.asset)
                        case .right: viewModel.swipeRightKeep(item.asset)
                        case .up: viewModel.swipeUpSave(item.asset)
                        case .down: viewModel.swipeDownCompress(item.asset)
                        }
                    },
                    canUndo: viewModel.canUndo,
                    onUndo: { viewModel.undo() }
                ) { item, content in
                    SwipeCardActions(asset: item.asset, preview: content?.image, viewModel: viewModel) {
                        newAlbumAsset = item.asset
                    }
                }
                .transition(.opacity)
            } else if viewModel.isLoading {
                ProgressView()
            } else {
                doneView
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
    }

    // MARK: Toolbar

    private var progressHeader: some View {
        let total = viewModel.assets.count
        let position = min(viewModel.currentIndex + 1, total)
        let fraction = total > 0 ? CGFloat(viewModel.currentIndex) / CGFloat(total) : 0
        let barWidth: CGFloat = 96

        return VStack(spacing: 6) {
            Text("\(position) из \(total)")
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textPrimary)

            Capsule()
                .fill(DS.Palette.textTertiary.opacity(0.3))
                .frame(width: barWidth, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(DS.Swatch.ocean.gradient)
                        .frame(width: max(4, barWidth * fraction), height: 4)
                }
        }
        .animation(.snappy, value: viewModel.currentIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Фото \(position) из \(total)")
    }

    private func openCompress() {
        guard !viewModel.compressQueue.isEmpty else { return }
        compressModel = viewModel.makeCompressModel()
        showsCompress = true
    }

    /// Photos queued for compression; opens the compress flow with them.
    private var compressButton: some View {
        let count = viewModel.compressQueue.count
        return Button(action: openCompress) {
            HStack(spacing: 6) {
                DSGlyphView(glyph: .squeeze, size: 17, weight: 0.11, style: AnyShapeStyle(DS.Swatch.grape.gradient))
                Text("\(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(DS.Palette.Tint.grape)
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 4)
            .animation(.snappy, value: count)
        }
        .accessibilityLabel("К сжатию: \(count) фото. Сжать")
    }

    private var trashButton: some View {
        NavigationLink {
            DeletionQueueView(viewModel: viewModel)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash.fill")
                    .symbolEffect(.bounce, value: viewModel.deletionQueue.count)
                if !viewModel.deletionQueue.isEmpty {
                    Text(viewModel.spaceToBeFreedFormatted)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(viewModel.deletionQueue.isEmpty ? DS.Palette.textTertiary : DS.Palette.Tint.delete)
            .padding(.horizontal, 4)
            .animation(.snappy, value: viewModel.deletionQueueBytes)
        }
        .disabled(viewModel.deletionQueue.isEmpty)
        .accessibilityLabel("К удалению: \(viewModel.deletionQueue.count), \(viewModel.spaceToBeFreedFormatted)")
    }

    // MARK: Done

    private var doneView: some View {
        let count = viewModel.deletionQueue.count
        let compressCount = viewModel.compressQueue.count
        let hasQueue = count > 0 || compressCount > 0

        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: .swipePhotos, size: 150, showsSparkles: true)
                .padding(DS.Spacing.xl)
                .dsGlossy(.ocean, radius: 44)

            VStack(spacing: DS.Spacing.xs) {
                Text(hasQueue ? "Готово" : "Всё чисто")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(hasQueue ? doneSummary : "Вы просмотрели все фото")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            Spacer()

            if hasQueue {
                VStack(spacing: DS.Spacing.s) {
                    if compressCount > 0 {
                        Button(action: openCompress) {
                            HStack(spacing: DS.Spacing.xs) {
                                DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: .white)
                                Text("Сжать \(compressCount) фото")
                                    .contentTransition(.numericText())
                            }
                        }
                        .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
                        .disabled(viewModel.isCleaning)
                    }

                    if count > 0 {
                        Button {
                            Task { await viewModel.cleanTrash() }
                        } label: {
                            Text("Удалить \(count) фото")
                        }
                        .buttonStyle(.dsDestructive)
                        .disabled(viewModel.isCleaning)

                        NavigationLink("Проверить") {
                            DeletionQueueView(viewModel: viewModel)
                        }
                        .buttonStyle(.dsSecondary)
                    }
                }
            }

            if viewModel.keptCount > 0 {
                KeptRestoreButton(count: viewModel.keptCount, noun: "фото") {
                    viewModel.restoreKept()
                }
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }
}

private extension PhotoSwipeScreen {
    var doneSummary: String {
        var parts: [String] = []
        if !viewModel.deletionQueue.isEmpty {
            parts.append("удалить \(viewModel.deletionQueue.count) · \(viewModel.spaceToBeFreedFormatted)")
        }
        if !viewModel.compressQueue.isEmpty {
            parts.append("сжать \(viewModel.compressQueue.count)")
        }
        return "Фото: " + parts.joined(separator: " · ")
    }
}

// MARK: - Helpers

private struct AssetItem: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

// MARK: - Preview deck (no PhotoKit)

private struct PreviewDeckHost: View {
    @State private var index = 0
    @State private var history: [SwipeDirection] = []

    private struct PreviewItem: Identifiable {
        let id: Int
        let url: URL
    }

    private let items = PhotoManager.previewMockImageURLs.enumerated().map { PreviewItem(id: $0.offset, url: $0.element) }

    var body: some View {
        SwipeDeck(
            items: Array(items[min(index, items.count)...]),
            load: { item, _ in
                guard
                    let (data, _) = try? await URLSession.shared.data(from: item.url),
                    let image = UIImage(data: data)
                else { return nil }
                return SwipeCardContent(image: image, title: "14 мая 2024", subtitle: "Live Photo · 3,4 МБ", isFavorite: item.id == 1)
            },
            onSwipe: { _, direction in
                history.append(direction)
                index += 1
            },
            canUndo: !history.isEmpty,
            onUndo: {
                guard let last = history.popLast() else { return nil }
                index -= 1
                return last
            }
        )
    }
}

#Preview {
    NavigationStack { PhotoSwipeScreen() }
}
