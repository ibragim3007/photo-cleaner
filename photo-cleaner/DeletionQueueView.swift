import SwiftUI
import Photos
import UIKit

/// Review screen for what the swipes marked. Deletion always; with `onCompress`, a second
/// tab holds the photos swiped down for compression, each tab with its own big action.
///
///  [ Удалить · 9 | Сжать · 3 ]     ← tabs only when both kinds can be here
///  ┌───┐┌───┐┌───┐
///  └───┘└───┘└───┘
///  [   Удалить 9 фото · 34 МБ   ]  ← red; on «Сжать» a violet «Сжать 3 фото»
struct DeletionQueueView: View {
    @ObservedObject var viewModel: PhotoViewModel
    /// Opens the compress flow for `compressQueue`. Without it the screen only deletes.
    var onCompress: (() -> Void)? = nil

    enum Tab: Hashable { case delete, compress }

    @State private var tab: Tab
    /// What the last delete removed — shown instead of «Пусто», with where the photos went.
    @State private var cleaned: (count: Int, bytes: Int64)?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    init(viewModel: PhotoViewModel, onCompress: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onCompress = onCompress
        // Only compression waiting: open straight on it.
        let compressOnly = onCompress != nil && viewModel.deletionQueue.isEmpty && !viewModel.compressQueue.isEmpty
        _tab = State(initialValue: compressOnly ? .compress : .delete)
    }

    private var hasCompressTab: Bool { onCompress != nil && !viewModel.compressQueue.isEmpty }
    /// The compress tab goes away once its queue is done; the screen falls back to deletion.
    private var activeTab: Tab { hasCompressTab ? tab : .delete }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.s) {
                if activeTab == .compress { compressNote }
                LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                    switch activeTab {
                    case .delete:
                        ForEach(viewModel.deletionQueue, id: \.localIdentifier) { asset in
                            DeletionQueueCell(asset: asset, removeLabel: String(localized: "Keep")) {
                                viewModel.keepFromQueue(asset)
                            }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    case .compress:
                        ForEach(viewModel.compressQueue) { photo in
                            DeletionQueueCell(
                                asset: photo.asset,
                                caption: DS.Format.bytes(photo.bytes),
                                removeLabel: String(localized: "Don't Compress")
                            ) {
                                viewModel.unqueueFromCompression(photo)
                            }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xl)
            .animation(DS.Motion.standard, value: viewModel.deletionQueue.map(\.localIdentifier))
            .animation(DS.Motion.standard, value: viewModel.compressQueue.map(\.id))
        }
        .id(activeTab)
        .safeAreaInset(edge: .top, spacing: 0) {
            if hasCompressTab {
                tabs
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, DS.Spacing.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if activeTab == .delete {
                if viewModel.deletionQueue.isEmpty, let cleaned {
                    DeletionDoneView(count: cleaned.count, bytes: cleaned.bytes)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if viewModel.deletionQueue.isEmpty {
                    DSEmptyState(
                        systemName: "checkmark",
                        tint: DS.Palette.Tint.keep,
                        title: String(localized: "Empty"),
                        message: String(localized: "Photos you mark for deletion will show up here")
                    )
                }
            }
        }
        // A system bar: the same scroll-edge ground as the navigation bar on top.
        .safeAreaBar(edge: .bottom) {
            switch activeTab {
            case .delete:
                if !viewModel.deletionQueue.isEmpty { deleteButton }
            case .compress:
                compressButton
            }
        }
        .dsScreenBackground()
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .animation(DS.Motion.standard, value: cleaned?.count)
        .animation(DS.Motion.standard, value: hasCompressTab)
    }

    private var navigationTitle: String {
        if hasCompressTab { return String(localized: "Marked") }
        return cleaned == nil ? String(localized: "To Delete") : ""
    }

    // MARK: Tabs

    /// Each tab wears its action's color, so the choice reads before the button does.
    private var tabs: some View {
        DSSegmentedPicker(
            selection: $tab,
            options: [.delete, .compress],
            swatch: activeTab == .delete ? .delete : .grape
        ) { option, isSelected in
            HStack(spacing: 6) {
                Text(option == .delete ? "Delete" : "Compress")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(String(option == .delete ? viewModel.deletionQueue.count : viewModel.compressQueue.count))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 7)
                    .frame(minHeight: 22)
                    .background(Capsule().fill(isSelected ? Color.white.opacity(0.22) : DS.Palette.surface))
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Delete

    private var deleteButton: some View {
        Button {
            Task { await clean() }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                if viewModel.isCleaning {
                    ProgressView().tint(DS.Swatch.delete.onFill)
                }
                Text("Delete \(viewModel.deletionQueue.count) photos · \(viewModel.spaceToBeFreedFormatted)")
                    .contentTransition(.numericText())
            }
        }
        .buttonStyle(.dsDestructive)
        .disabled(viewModel.isCleaning)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.s)
        .padding(.bottom, DS.Spacing.xs)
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

    // MARK: Compress

    /// What happens next, so «Сжать» doesn't feel like a leap.
    private var compressNote: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: .squeeze, swatch: .grape, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Photos get lighter but stay in your library")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Next, pick how much to compress and compare before and after. Photos that are already small get skipped")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.s)
        .dsSurface(radius: DS.Radius.l)
        .accessibilityElement(children: .combine)
    }

    private var compressButton: some View {
        Button {
            DSHaptics.shared.play(.tap)
            onCompress?()
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Swatch.grape.onFill)
                Text("Compress \(viewModel.compressQueue.count) photos")
                    .contentTransition(.numericText())
            }
        }
        .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.s)
        .padding(.bottom, DS.Spacing.xs)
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
///
/// With the swipe bar's prize earned (`CompressGift`), «Открыть подарок» takes the place of
/// «Продолжить»: the box opens over the screen and drops three free compressions.
struct DeletionDoneView: View {
    let count: Int
    let bytes: Int64
    var media: SwipeMediaKind = .photos
    /// «Продолжить»; Home when `nil`. Also called once the gift is closed with «Позже».
    var onContinue: (() -> Void)? = nil

    @Environment(\.openURL) private var openURL
    @Environment(\.goHome) private var goHome
    @State private var compressGift = CompressGift.shared
    @State private var showsGift = false
    @State private var closedGiftLater = false

    private let swatch = DS.Swatch.grape

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            badge

            VStack(spacing: DS.Spacing.xs) {
                Text(media == .photos ? "Deleted \(count) photos" : "Deleted \(count) videos")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .monospacedDigit()
                Text("It's not permanent: deleted items stay in Recently Deleted in the Photos app for 30 days, and you can restore them")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, DS.Spacing.m)

            Spacer()

            VStack(spacing: DS.Spacing.s) {
                pathCard

                if compressGift.isReady {
                    // The gift is the way on; the album is one tap aside.
                    Button(action: openPhotos) { openPhotosLabel }
                        .buttonStyle(.dsSecondary)
                        .accessibilityHint("Opens the Photos app")

                    Button(action: openGift) {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: "gift.fill")
                                .font(.system(size: 17, weight: .bold))
                            Text("Open the Gift")
                        }
                    }
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .gold))
                    .accessibilityHint("\(CompressGift.size) free compressions inside")
                } else {
                    Button(action: openPhotos) { openPhotosLabel }
                        .buttonStyle(DSPrimaryButtonStyle())
                        .accessibilityHint("Opens the Photos app")

                    Button("Continue") {
                        DSHaptics.shared.play(.tap)
                        if let onContinue { onContinue() } else { goHome() }
                    }
                    .buttonStyle(.dsSecondary)
                    .accessibilityHint("Returns to the Home screen")
                }
            }
            .animation(DS.Motion.standard, value: compressGift.isReady)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
        .fullScreenCover(isPresented: $showsGift, onDismiss: {
            // «Позже»: on to what's next rather than back to «Удалено».
            if closedGiftLater, let onContinue { onContinue() }
        }) {
            CompressGiftReveal(
                onCompress: {
                    showsGift = false
                    CompressGiftReveal.openVideoCompression()
                },
                onClose: {
                    closedGiftLater = true
                    showsGift = false
                }
            )
        }
    }

    private var openPhotosLabel: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Open Photos")
            Image(systemName: "arrow.up.right")
                .font(.system(size: 14, weight: .bold, design: .rounded))
        }
    }

    /// The compressions land on the balance now; the cover is the celebration.
    private func openGift() {
        guard compressGift.open() != nil else { return }
        DSHaptics.shared.play(.tap)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showsGift = true }
    }

    /// The same bin as everywhere in the app, with a check: done here, but kept over there.
    private var badge: some View {
        DSGlyphView(glyph: .trash, size: 46, weight: 0.08, color: swatch.onFill)
            .frame(width: 104, height: 104)
            .dsTile(swatch, radius: DS.Radius.xl)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.Swatch.keep.onFill)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(DS.Swatch.keep.fill))
                    // A ring in the screen's color cuts the badge out of the tile.
                    .overlay(Circle().strokeBorder(DS.Palette.background, lineWidth: 3))
                    .offset(x: 8, y: 8)
            }
            .accessibilityHidden(true)
    }

    private var pathCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(bytes > 0 ? "\(DS.Format.bytes(bytes)) comes back once you empty it" : "To free up space right away")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
                .monospacedDigit()
            RecentlyDeletedPath()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .dsSurface(radius: DS.Radius.l)
        .accessibilityElement(children: .combine)
    }

    private func openPhotos() {
        DSHaptics.shared.play(.tap)
        if let url = URL(string: "photos-redirect://") { openURL(url) }
    }
}

/// Square thumbnail with a scrim «back out» button and an optional size chip.
/// Shared by every «к удалению» grid, so they all look the same.
struct DeletionQueueCell: View {
    let asset: PHAsset
    var caption: String? = nil
    let removeLabel: String
    let onRemove: () -> Void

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
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline) }
            .overlay(alignment: .bottomLeading) {
                if let caption {
                    Text(caption)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textOnColor)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 20)
                        .background(Capsule().fill(DS.Palette.scrim))
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .frame(width: 26, height: 26)
                        // Over a photo: a flat scrim disc keeps the arrow readable.
                        .background(Circle().fill(DS.Palette.scrim))
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.85))
                .padding(6)
                .accessibilityLabel(removeLabel)
            }
            .animation(.easeOut(duration: 0.2), value: image)
            .task(id: asset.localIdentifier) {
                let side = 240 * displayScale
                image = await PhotoManager.shared.requestThumbnail(
                    for: asset,
                    targetSize: CGSize(width: side, height: side),
                    contentMode: .aspectFill
                )
            }
    }
}
