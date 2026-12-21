import SwiftUI

/// «Свайпы»: what each of the four swipes does on the photo and video decks.
///
/// A card sits in the middle with four of the five actions around it, exactly where the
/// finger would throw it. Tap a direction, then tap the action it should carry: the two
/// actions trade places — or, for the one off the board, the old one steps off — so every
/// swipe always means something.
struct SwipeGesturesScreen: View {
    @State private var gestures = SwipeGestures.shared
    @State private var selected: SwipeDirection = .left

    private var map: SwipeGestureMap { gestures.map }
    private var selectedAction: SwipeAction { map.action(for: selected) }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                SwipeCompass(map: map, selected: selected, onSelect: select)
                    .padding(.top, DS.Spacing.s)
                    .dsAppear(index: 0)

                picker
                    .padding(.horizontal, DS.Spacing.screen)
                    .dsAppear(index: 1)

                Text("For Swipe Photos and\u{00A0}Swipe Videos")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .multilineTextAlignment(.center)
                    .dsAppear(index: 2)
            }
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .navigationTitle("Swipes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !map.isStandard {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset", action: reset)
                }
            }
        }
    }

    // MARK: Picker

    /// «Свайп влево» and the five actions it can carry; the current one is filled.
    private var picker: some View {
        VStack(spacing: DS.Spacing.m) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: selected.arrowSymbol)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(selectedAction.style.swatch.ink)
                    .contentTransition(.symbolEffect(.replace))
                Text("Swipe \(selected.phrase)")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            HStack(spacing: DS.Spacing.xxs) {
                ForEach(SwipeAction.allCases) { action in
                    option(action)
                }
            }
        }
        .padding(.top, DS.Spacing.m)
        .padding([.horizontal, .bottom], DS.Spacing.s)
        .dsSurface(radius: DS.Radius.l)
    }

    private func option(_ action: SwipeAction) -> some View {
        let isOn = action == selectedAction
        let style = action.style
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        return Button {
            assign(action)
        } label: {
            VStack(spacing: DS.Spacing.xs) {
                ActionBadge(icon: style.icon, swatch: style.swatch, isFilled: isOn, size: 40)
                Text(style.label)
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(isOn ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.s)
            .background {
                shape.fill(isOn ? style.swatch.soft : Color.clear)
            }
            .contentShape(shape)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(style.label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Actions

    private func select(_ direction: SwipeDirection) {
        guard direction != selected else { return }
        DSHaptics.shared.play(.tap)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.74)) { selected = direction }
    }

    private func assign(_ action: SwipeAction) {
        guard action != selectedAction else { return }
        DSHaptics.shared.play(.save)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
            gestures.assign(action, to: selected)
        }
    }

    private func reset() {
        DSHaptics.shared.play(.undo)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
            gestures.reset()
        }
    }
}

// MARK: - Compass

/// The card with the four actions on the board around it. The card leans toward the chosen
/// direction and takes its color as a flat border; when two actions trade places their badges
/// glide across, and one coming on or off the board fades in place.
private struct SwipeCompass: View {
    let map: SwipeGestureMap
    let selected: SwipeDirection
    let onSelect: (SwipeDirection) -> Void

    private let cardSize = CGSize(width: 124, height: 166)
    private let slotSize = CGSize(width: 84, height: 82)
    private let badgeSize: CGFloat = 54
    /// Between the card's edge and a slot; the arrow sits in it.
    private let gap: CGFloat = 30

    var body: some View {
        let action = map.action(for: selected)
        ZStack {
            card(action)

            ForEach(SwipeDirection.allCases, id: \.self) { direction in
                arrow(direction)
            }

            // Keyed by action, so a swap moves the two badges instead of swapping their art.
            ForEach(SwipeAction.allCases) { action in
                if let direction = map.direction(for: action) {
                    slot(action, at: direction)
                        .transition(.opacity)
                }
            }
        }
        .frame(
            width: cardSize.width + 2 * (gap + slotSize.width),
            height: cardSize.height + 2 * (gap + slotSize.height)
        )
        .frame(maxWidth: .infinity)
    }

    // MARK: Card

    private func card(_ action: SwipeAction) -> some View {
        let style = action.style
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return DS.Palette.surfaceMuted
            .overlay {
                Image("story-canoe")
                    .resizable()
                    .scaledToFill()
            }
            .overlay {
                ActionBadge(icon: style.icon, swatch: style.swatch, isFilled: true, size: 46)
                    .id(action)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(style.swatch.fill, lineWidth: 3) }
            .frame(width: cardSize.width, height: cardSize.height)
            .rotationEffect(.degrees(Double(selected.sign) * 6), anchor: .bottom)
            .offset(x: selected.sign * nudge, y: selected.verticalSign * nudge)
            .accessibilityHidden(true)
    }

    /// How far the card leans toward the chosen direction.
    private let nudge: CGFloat = 12

    // MARK: Around it

    private func center(of direction: SwipeDirection) -> CGSize {
        let x = cardSize.width / 2 + gap + slotSize.width / 2
        let y = cardSize.height / 2 + gap + slotSize.height / 2
        return CGSize(width: direction.sign * x, height: direction.verticalSign * y)
    }

    private func arrow(_ direction: SwipeDirection) -> some View {
        let isOn = direction == selected
        let style = map.action(for: direction).style
        // The chosen arrow rides ahead of the leaning card instead of slipping under it.
        let push = isOn ? nudge * 0.75 : 0
        let x = cardSize.width / 2 + gap / 2 + 2 + push
        let y = cardSize.height / 2 + gap / 2 + 2 + push
        return Image(systemName: direction.chevronSymbol)
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .foregroundStyle(isOn ? style.swatch.ink : DS.Palette.textTertiary)
            .offset(x: direction.sign * x, y: direction.verticalSign * y)
            .accessibilityHidden(true)
    }

    private func slot(_ action: SwipeAction, at direction: SwipeDirection) -> some View {
        let isOn = direction == selected
        let style = action.style
        return Button {
            onSelect(direction)
        } label: {
            VStack(spacing: 6) {
                ActionBadge(icon: style.icon, swatch: style.swatch, isFilled: true, size: badgeSize)
                    .background {
                        Circle()
                            .strokeBorder(style.swatch.ink, lineWidth: DS.Line.emphasis)
                            .padding(-5)
                            .opacity(isOn ? 1 : 0)
                            .scaleEffect(isOn ? 1 : 0.8)
                    }
                Text(style.label)
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(isOn ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: slotSize.width, height: slotSize.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .scaleEffect(isOn ? 1.06 : 1)
        .offset(center(of: direction))
        .accessibilityLabel("Swipe \(direction.phrase)")
        .accessibilityValue(style.label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Badge

/// Flat round action badge: a solid swatch circle with a white icon, or — when not
/// filled — the swatch's soft ground with the icon in its ink.
private struct ActionBadge: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    var isFilled: Bool
    let size: CGFloat

    var body: some View {
        let tint = isFilled ? swatch.onFill : swatch.ink
        Group {
            switch icon {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                    .foregroundStyle(tint)
            case .glyph(let glyph):
                DSGlyphView(glyph: glyph, size: size * 0.48, weight: 0.13, color: tint)
            }
        }
        .frame(width: size, height: size)
        .background(Circle().fill(isFilled ? swatch.fill : swatch.soft))
        .accessibilityHidden(true)
    }
}

private extension SwipeDirection {
    var chevronSymbol: String {
        switch self {
        case .left: "chevron.left"
        case .right: "chevron.right"
        case .up: "chevron.up"
        case .down: "chevron.down"
        }
    }

    var arrowSymbol: String {
        switch self {
        case .left: "arrow.left"
        case .right: "arrow.right"
        case .up: "arrow.up"
        case .down: "arrow.down"
        }
    }
}

#Preview("Свайпы — Light") {
    NavigationStack { SwipeGesturesScreen() }
}

#Preview("Свайпы — Dark") {
    NavigationStack { SwipeGesturesScreen() }
        .preferredColorScheme(.dark)
}
