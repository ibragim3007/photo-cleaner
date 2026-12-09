import SwiftUI
import Photos
import UIKit

/// Glass buttons in the top card's corner: share the photo, or put it in an album.
struct SwipeCardActions: View {
    let asset: PHAsset
    let preview: UIImage?
    @ObservedObject var viewModel: PhotoViewModel
    let onNewAlbum: () -> Void

    private var haptics: DSHaptics { .shared }

    private var isInAnyAlbum: Bool {
        viewModel.albumMembership[asset.localIdentifier]?.isEmpty == false
    }

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ShareLink(
                item: ShareablePhoto(asset: asset),
                preview: SharePreview("Фото", image: Image(uiImage: preview ?? UIImage()))
            ) {
                glassIcon("square.and.arrow.up")
            }
            .accessibilityLabel("Поделиться")

            Menu {
                albumMenu
            } label: {
                glassIcon(isInAnyAlbum ? "rectangle.stack.fill" : "rectangle.stack.badge.plus")
                    .contentTransition(.symbolEffect(.replace))
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Добавить в альбом")
        }
        // Dark glass keeps the white icons readable on any photo.
        .environment(\.colorScheme, .dark)
    }

    // MARK: Menu

    @ViewBuilder
    private var albumMenu: some View {
        Section {
            let inMoments = viewModel.isInMoments(asset)
            Button {
                haptics.play(inMoments ? .tap : .save)
                Task { await viewModel.toggleMoments(asset) }
            } label: {
                Label(PhotoManager.momentsAlbumTitle, systemImage: inMoments ? "checkmark" : "star")
            }
        }

        if !viewModel.otherAlbums.isEmpty {
            Section("Мои альбомы") {
                ForEach(viewModel.otherAlbums) { album in
                    let isMember = viewModel.isIn(asset, album: album)
                    Button {
                        haptics.play(isMember ? .tap : .save)
                        Task { await viewModel.toggle(asset, in: album) }
                    } label: {
                        Label(album.title, systemImage: isMember ? "checkmark" : "rectangle.stack")
                    }
                }
            }
        }

        Section {
            Button(action: onNewAlbum) {
                Label("Новый альбом…", systemImage: "plus")
            }
        }
    }

    private func glassIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .glassEffect(.regular.interactive(), in: .circle)
            // The whole circle takes the tap, not just the icon's strokes.
            .contentShape(.circle)
    }
}
