import AVFoundation
import SwiftUI

/// The clips are short, silent previews. Sizes and resolutions represent example originals.
struct DemoVideo: VideoCardSource {
    let id: String
    let bytes: Int64
    let pixelSize = CGSize(width: 2160, height: 2880)
    let duration: TimeInterval = 6
    var resolutionTitle: String { DS.Format.resolution(shortSide: pixelSize.width) }

    func playerItem() async -> AVPlayerItem? {
        guard let url = Bundle.main.url(forResource: "demo-\(id)", withExtension: "mp4") else { return nil }
        return AVPlayerItem(url: url)
    }
}

struct DemoSwipeDeck: View {
    let isVideo: Bool
    @Binding var history: [SwipeDirection]

    struct Card: Identifiable {
        let id: String
        let bytes: Int64
        var video: DemoVideo { DemoVideo(id: id, bytes: bytes) }
    }

    static let photos = [
        Card(id: "canoe", bytes: 4_200_000),
        Card(id: "alley", bytes: 3_400_000),
        Card(id: "pug", bytes: 3_900_000),
        Card(id: "fjord", bytes: 5_600_000)
    ]
    static let videos = [
        Card(id: "hiker", bytes: 85_000_000),
        Card(id: "waterfall", bytes: 47_000_000),
        Card(id: "sea", bytes: 21_000_000)
    ]

    private var cards: [Card] { isVideo ? Self.videos : Self.photos }
    private var style: SwipeDeckStyle { isVideo ? .videos : .photos }
    private var isDone: Bool { history.count == cards.count }

    var body: some View {
        ZStack {
            SwipeDeck(
                items: Array(cards.dropFirst(history.count)),
                style: style,
                isEmbedded: true,
                load: { card, _ in
                    guard let image = UIImage(named: "story-\(card.id)") else { return nil }
                    let detail = isVideo ? DS.Format.duration(card.video.duration) : DS.Format.bytes(card.bytes)
                    return SwipeCardContent(image: image, subtitle: detail)
                },
                onSwipe: { card, direction in
                    guard cards.dropFirst(history.count).first?.id == card.id else { return }
                    history.append(direction)
                },
                canUndo: !history.isEmpty,
                onUndo: { history.popLast() },
                caption: { card, direction in
                    direction == .left ? "−\(DS.Format.bytes(card.bytes))" : style[direction].label
                },
                accessory: { _, _ in
                    Text("\(min(history.count + 1, cards.count)) / \(cards.count)")
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, DS.Spacing.xs)
                        .background(.black.opacity(0.5), in: .capsule)
                },
                media: { card, content, isTop in
                    if isVideo {
                        VideoCardMedia(video: card.video, content: content, isTop: isTop, isMuted: true)
                    }
                }
            )
            .padding(.top, DS.Spacing.s)
            .opacity(isDone ? 0 : 1)
            .allowsHitTesting(!isDone)
            .accessibilityHidden(isDone)

            if isDone { review }
        }
    }

    private var review: some View {
        VStack(spacing: DS.Spacing.m) {
            Text(isVideo ? "Видео разобраны" : "Фото разобраны")
                .dsFont(DS.Typography.title)
            HStack(spacing: DS.Spacing.xs) {
                ForEach(Array(zip(cards, history)), id: \.0.id) { card, direction in
                    let action = style[direction]
                    VStack(spacing: DS.Spacing.s) {
                        Image("story-\(card.id)")
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: DS.Radius.m))
                            .overlay(alignment: .bottom) {
                                DSGlossyBadge(icon: action.icon, swatch: action.swatch, size: 28)
                                    .offset(y: 8)
                            }
                        Text(action.label)
                            .dsFont(DS.Typography.caption)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(DS.Format.bytes(card.bytes)). \(action.accessibilityLabel)")
                }
            }
            .frame(maxHeight: 190)
            HStack(spacing: DS.Spacing.l) {
                Button("Отменить") { withAnimation { _ = history.popLast() } }
                Button("Повторить") { withAnimation { history.removeAll() } }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .padding(.horizontal, DS.Spacing.screen)
    }
}
