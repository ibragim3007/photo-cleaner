import SwiftUI
import Photos
import UIKit

/// Review screen: everything queued for deletion, with one destructive action.
struct DeletionQueueView: View {
    @ObservedObject var viewModel: PhotoViewModel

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
            if viewModel.deletionQueue.isEmpty {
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
                    Task { await viewModel.cleanTrash() }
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
        .navigationTitle("К удалению")
        .navigationBarTitleDisplayMode(.inline)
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
                    viewModel.unqueueFromDeletion(asset)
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
