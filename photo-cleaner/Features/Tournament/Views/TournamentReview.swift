import SwiftUI

/// The losers, checked by eye before they go: a tap opens one full screen, the arrow
/// spares it, one red button deletes the rest.
struct TournamentReview: View {
    @State private var tournament = Tournament.shared
    @State private var paywall: PaywallSource?
    @State private var previewID: String?
    @State private var isPreviewing = false
    /// What the viewer pages through: kept as opened, so sparing one doesn't pull a page away.
    @State private var previewed: [SimilarPhoto] = []
    @Namespace private var previewZoom
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        let photos = tournament.marked
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                    ForEach(photos) { photo in
                        DeletionQueueCell(asset: photo.asset, removeLabel: String(localized: "Keep")) {
                            withAnimation(DS.Motion.standard) { tournament.setMarked(false, photo) }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                        .onTapGesture { open(photo) }
                        .matchedTransitionSource(id: photo.id, in: previewZoom) { source in
                            source.clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                        .accessibilityElement(children: .contain)
                        .accessibilityAction(named: Text("Opens full screen")) { open(photo) }
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.vertical, DS.Spacing.s)
            }
            .overlay {
                if photos.isEmpty {
                    DSEmptyState(
                        systemName: "checkmark",
                        tint: DS.Palette.Tint.keep,
                        title: String(localized: "Empty"),
                        message: String(localized: "Nothing selected for deletion")
                    )
                }
            }
            .background(DS.Palette.sheet.ignoresSafeArea())
            .navigationTitle("For deletion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if !photos.isEmpty {
                    Button(action: delete) {
                        HStack(spacing: DS.Spacing.xs) {
                            if tournament.isDeleting {
                                ProgressView().tint(DS.Swatch.delete.onFill)
                            } else {
                                ProActionIcon()
                            }
                            Text("Delete \(photos.count) photos · \(DS.Format.bytes(tournament.markedBytes))")
                                .contentTransition(.numericText())
                        }
                    }
                    .buttonStyle(.dsDestructive)
                    .disabled(tournament.isDeleting)
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.vertical, DS.Spacing.xs)
                }
            }
        }
        .fullScreenCover(isPresented: $isPreviewing) {
            SimilarPhotoViewer(
                photos: previewed,
                selection: $previewID,
                isMarked: tournament.isMarked,
                setMarked: tournament.setMarked
            )
            .navigationTransition(.zoom(sourceID: previewID ?? "", in: previewZoom))
        }
        .fullScreenCover(item: $paywall) { source in
            PaywallView(source: source, subject: PaywallSubject(photos: photos))
        }
    }

    private func open(_ photo: SimilarPhoto) {
        previewed = tournament.marked
        previewID = photo.id
        isPreviewing = true
    }

    private func delete() {
        ProGate.run(.tournamentDelete, paywall: $paywall) {
            Task {
                if await tournament.deleteMarked() { dismiss() }
            }
        }
    }
}
