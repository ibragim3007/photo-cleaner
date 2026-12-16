import Photos
import SwiftUI

// MARK: - Deck

/// Swipe deck over a grid's selection. `picks` is the direction that ticks an item —
/// left where the grid picks what to delete, right where it picks what to compress;
/// the other direction unticks it. Once every card is swiped, `finish` takes over.
struct SelectionSwipeView<Item: Identifiable & Sendable, Accessory: View, Media: View, Finish: View>: View where Item.ID == String {
    let session: SwipeReviewSession<Item>
    let source: SwipeReviewSource
    let items: () -> [Item]
    let style: SwipeDeckStyle
    let picks: SwipeDirection
    let isSelected: (Item) -> Bool
    let setSelected: (Item, Bool) -> Void
    /// Item and the card's size in pixels.
    let load: (Item, CGSize) async -> SwipeCardContent?
    var caption: ((Item, SwipeDirection) -> String?)? = nil
    /// «Спрятать» on the cards; the session drops the card before the screen hears of it.
    var vault: SwipeVaultAction<Item>? = nil
    @ViewBuilder let accessory: (Item, SwipeCardContent?) -> Accessory
    @ViewBuilder let media: (Item, SwipeCardContent?, Bool) -> Media
    @ViewBuilder let finish: () -> Finish

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            if session.source != source {
                ProgressView()
            } else if session.done == session.total {
                finish()
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                SwipeDeck(
                    items: session.visible(limit: SwipeDeck<Item, Accessory, Media>.depthCount),
                    style: style,
                    load: { [displayScale] item, size in
                        await load(item, CGSize(width: size.width * displayScale, height: size.height * displayScale))
                    },
                    onSwipe: swipe,
                    canUndo: session.canUndo,
                    onUndo: undo,
                    caption: caption,
                    vault: vault.map { action in
                        SwipeVaultAction(hide: action.hide) { item in
                            session.drop(item.id)
                            action.commit(item)
                        }
                    },
                    accessory: accessory,
                    media: media
                )
                .id(source.key)
                .transition(.opacity)
            }
        }
        .animation(DS.Motion.standard, value: session.source == source && session.done == session.total)
        .task(id: source) { await session.prepare(for: source, items: items) }
    }

    private func swipe(_ item: Item, _ direction: SwipeDirection) {
        guard session.source == source,
              session.record(item.id, direction, wasSelected: isSelected(item)) else { return }
        setSelected(item, direction == picks)
    }

    private func undo() -> SwipeDirection? {
        guard session.source == source, let step = session.popLast() else { return nil }
        setSelected(step.item, step.wasSelected)
        return step.direction
    }
}

extension SelectionSwipeView where Media == EmptyView {
    init(
        session: SwipeReviewSession<Item>,
        source: SwipeReviewSource,
        items: @escaping () -> [Item],
        style: SwipeDeckStyle,
        picks: SwipeDirection,
        isSelected: @escaping (Item) -> Bool,
        setSelected: @escaping (Item, Bool) -> Void,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        vault: SwipeVaultAction<Item>? = nil,
        @ViewBuilder accessory: @escaping (Item, SwipeCardContent?) -> Accessory,
        @ViewBuilder finish: @escaping () -> Finish
    ) {
        self.init(
            session: session, source: source, items: items, style: style, picks: picks,
            isSelected: isSelected, setSelected: setSelected, load: load, caption: caption,
            vault: vault, accessory: accessory, media: { _, _, _ in EmptyView() }, finish: finish
        )
    }
}

extension SelectionSwipeView where Accessory == EmptyView, Media == EmptyView {
    init(
        session: SwipeReviewSession<Item>,
        source: SwipeReviewSource,
        items: @escaping () -> [Item],
        style: SwipeDeckStyle,
        picks: SwipeDirection,
        isSelected: @escaping (Item) -> Bool,
        setSelected: @escaping (Item, Bool) -> Void,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        vault: SwipeVaultAction<Item>? = nil,
        @ViewBuilder finish: @escaping () -> Finish
    ) {
        self.init(
            session: session, source: source, items: items, style: style, picks: picks,
            isSelected: isSelected, setSelected: setSelected, load: load, caption: caption,
            vault: vault, accessory: { _, _ in EmptyView() }, media: { _, _, _ in EmptyView() }, finish: finish
        )
    }
}

extension SwipeCardContent {
    /// A library photo (or a video's poster) as a card: date on top, `subtitle` under it.
    static func asset(_ asset: PHAsset, pixels: CGSize, subtitle: String?) async -> SwipeCardContent? {
        guard let image = await PhotoManager.shared.requestThumbnail(for: asset, targetSize: pixels) else { return nil }
        return SwipeCardContent(
            image: image,
            title: asset.creationDate.map(DS.Format.date),
            subtitle: subtitle,
            isFavorite: asset.isFavorite
        )
    }
}

// MARK: - Finish

/// End of a swipe pass: what it came to, the mode's main action, and the way back to the grid.
struct SwipeReviewFinish<Actions: View>: View {
    let mode: AppMode
    let title: String
    let message: String
    var onUndo: (() -> Void)?
    let onRestart: () -> Void
    let onGrid: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: mode, size: 132, showsSparkles: true)
                .padding(DS.Spacing.xl)
                .dsGlossy(mode.swatch, radius: 42)

            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(message)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
            }

            Spacer()

            VStack(spacing: DS.Spacing.s) {
                actions()

                Button(action: onGrid) {
                    Label {
                        Text("Открыть сеткой")
                    } icon: {
                        DSGlyphView(glyph: .grid, size: 18, weight: 0.1, color: DS.Palette.textPrimary)
                    }
                }
                .buttonStyle(.dsSecondary)

                HStack(spacing: DS.Spacing.l) {
                    if let onUndo {
                        quiet("Вернуть последнее", systemImage: "arrow.uturn.backward") {
                            DSHaptics.shared.play(.undo)
                            onUndo()
                        }
                    }
                    quiet("Пройти заново", systemImage: "arrow.counterclockwise") {
                        DSHaptics.shared.play(.deal)
                        onRestart()
                    }
                }
                .padding(.top, DS.Spacing.xxs)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private func quiet(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
    }
}

// MARK: - Toolbar

/// What the swipes picked for compression so far; opens the setup with it.
struct SwipeCompressCounter: View {
    let count: Int
    let noun: String
    let swatch: DS.Swatch
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                DSGlyphView(glyph: .squeeze, size: 17, weight: 0.11, style: AnyShapeStyle(swatch.gradient))
                Text("\(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(tint)
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 4)
            .animation(.snappy, value: count)
        }
        .accessibilityLabel("К сжатию: \(count) \(noun). Сжать")
    }
}

// MARK: - Screen helpers

extension View {
    /// While cards are up, the deck's own full-screen mesh covers everything — skip the aurora
    /// behind it, whose blur the GPU would otherwise keep recompositing.
    func swipeReviewBackground(_ isSwiping: Bool) -> some View {
        background {
            if isSwiping {
                DS.Palette.background.ignoresSafeArea()
            } else {
                DSAuroraBackground()
            }
        }
    }
}
