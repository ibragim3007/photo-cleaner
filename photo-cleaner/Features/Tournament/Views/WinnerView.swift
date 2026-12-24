import Photos
import SwiftUI

/// The best shot, crowned. After a series: what goes for deletion and the next series.
/// After a cup: the photo is in the hall, share it or play again.
struct WinnerView: View {
    let board: MatchScreen.Board
    let asset: PHAsset?
    let image: UIImage?
    let onReview: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void

    @State private var tournament = Tournament.shared
    @State private var sharer = SwipeSharer()
    @State private var isSharing = false
    @State private var isCrowned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isCup: Bool { board.cup != nil }
    /// Every shot of the series was spared: there's no best one to crown.
    private var hasBest: Bool { isCup || board.lost > 0 }

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            photo
            VStack(spacing: DS.Spacing.xxs) {
                Text(title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let cup = board.cup {
                    Text("Best of \(cup), now in the hall of fame")
                        .dsFont(DS.Typography.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .multilineTextAlignment(.center)
            actions
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
        .overlay {
            if isCup, !reduceMotion { TournamentConfetti().ignoresSafeArea() }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.55).delay(0.25)) {
                isCrowned = true
            }
        }
    }

    private var photo: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
        let ratio = asset.map { CGFloat($0.pixelWidth) / CGFloat(max(1, $0.pixelHeight)) } ?? 0.75
        return DS.Palette.surfaceMuted
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Swatch.gold.fill, lineWidth: hasBest ? 4 : 0) }
            .aspectRatio(ratio, contentMode: .fit)
            .overlay(alignment: .top) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(DS.Swatch.gold.onFill)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(DS.Swatch.gold.fill))
                    .background(Circle().inset(by: -4).fill(DS.Palette.background))
                    .offset(y: isCrowned ? -28 : -90)
                    .opacity(isCrowned && hasBest ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.top, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Photo")
    }

    private var title: String {
        if isCup { return String(localized: "Cup winner") }
        return hasBest ? String(localized: "Best shot") : String(localized: "Kept them all")
    }

    private var actions: some View {
        VStack(spacing: DS.Spacing.xxs) {
            if isCup {
                Button("Play Another Cup", action: onNext)
                    .buttonStyle(.dsPrimary)
                quiet {
                    HStack(spacing: DS.Spacing.xs) {
                        if isSharing { ProgressView() }
                        Text("Share")
                    }
                } action: { share() }
                    .disabled(isSharing || asset == nil)
            } else {
                if !tournament.ready.isEmpty {
                    Button("Next Series", action: onNext)
                        .buttonStyle(.dsPrimary)
                } else if tournament.isSearching {
                    Button {} label: { ProgressView().tint(DS.Palette.onAccent) }
                        .buttonStyle(.dsPrimary)
                        .disabled(true)
                        .accessibilityLabel("Searching")
                } else {
                    Button("Done", action: onClose)
                        .buttonStyle(.dsPrimary)
                }
                // Keeps its place when empty, so the button above doesn't move.
                quiet {
                    Text("For deletion: \(tournament.marked.count) · \(DS.Format.bytes(tournament.markedBytes))")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                } action: { onReview() }
                    .opacity(tournament.marked.isEmpty ? 0 : 1)
                    .disabled(tournament.marked.isEmpty)
                    .accessibilityHidden(tournament.marked.isEmpty)
            }
        }
    }

    private func quiet<Label: View>(@ViewBuilder label: () -> Label, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .dsFont(DS.Typography.button)
                .foregroundStyle(DS.Palette.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle())
    }

    private func share() {
        guard let asset else { return }
        isSharing = true
        Task {
            await sharer.share(asset)
            isSharing = false
        }
    }
}

/// One burst of flat paper in the app's colors, then nothing.
private struct TournamentConfetti: View {
    private struct Piece {
        let x = Double.random(in: 0...1)
        let delay = Double.random(in: 0...0.5)
        let speed = Double.random(in: 0.55...1)
        let sway = Double.random(in: -40...40)
        let spin = Double.random(in: 2...7)
        let side = Double.random(in: 7...12)
        let color = [DS.Swatch.gold, .ocean, .sunset, .keep, .grape].randomElement()!.fill
    }

    private static let duration = 2.6
    @State private var pieces = (0..<70).map { _ in Piece() }
    @State private var start = Date.now
    @State private var isOver = false

    var body: some View {
        if !isOver {
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSince(start)
                Canvas { canvas, size in
                    for piece in pieces {
                        let age = (time - piece.delay) * piece.speed
                        guard age > 0 else { continue }
                        let y = -20 + size.height * 0.75 * age * (0.4 + age * 0.35)
                        let x = size.width * piece.x + piece.sway * sin(age * 3)
                        var paper = canvas
                        paper.opacity = max(0, min(1, (Self.duration - time) * 1.6))
                        paper.translateBy(x: x, y: y)
                        paper.rotate(by: .radians(age * piece.spin))
                        paper.scaleBy(x: 1, y: abs(cos(age * piece.spin)) * 0.8 + 0.2)
                        paper.fill(
                            Path(roundedRect: CGRect(x: -piece.side / 2, y: -piece.side / 3, width: piece.side, height: piece.side * 0.66), cornerRadius: 2),
                            with: .color(piece.color)
                        )
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(Self.duration))
                isOver = true
            }
        }
    }
}
