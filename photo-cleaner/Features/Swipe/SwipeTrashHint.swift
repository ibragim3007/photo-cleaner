import SwiftUI

/// One-time snackbar after the first swipe to delete: nothing is gone yet, it waits in the
/// queue until checked, and undo brings it back. Shown once per deck kind.
struct SwipeTrashHint {
    let storageKey: String
    let swatch: DS.Swatch
    let title: String
    /// Where deleted items wait and how they're finally removed.
    let message: String

    static let photos = SwipeTrashHint(
        storageKey: "swipeTrashHint.photos.seen",
        swatch: .ocean,
        title: "Фото ещё не\u{00A0}удалено",
        message: "Оно ждёт в\u{00A0}корзине вверху — очистите её, когда всё проверите."
    )

    static let videos = SwipeTrashHint(
        storageKey: "swipeTrashHint.videos.seen",
        swatch: .sunset,
        title: "Видео ещё не\u{00A0}удалено",
        message: "Оно ждёт в\u{00A0}итоге вверху — удалите всё разом, когда проверите."
    )

    /// How long the hint stays up unless dismissed.
    static let duration: Duration = .seconds(7)

    var isSeen: Bool { UserDefaults.standard.bool(forKey: storageKey) }

    func markSeen() { UserDefaults.standard.set(true, forKey: storageKey) }

    /// Debug: `-resetSwipeGuide` brings the hints back too.
    static func resetAll() {
        for hint in [photos, videos] {
            UserDefaults.standard.removeObject(forKey: hint.storageKey)
        }
    }
}

/// Glass card that floats just above the deck's buttons.
/// Its trash icon matches the queue; the inline ↶ matches the undo button pulsing below.
struct SwipeTrashHintView: View {
    let hint: SwipeTrashHint
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            icon

            VStack(alignment: .leading, spacing: 3) {
                Text(hint.title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("\(hint.message) Ошиблись? Жмите \(undoGlyph)")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hint.title). \(hint.message) Ошиблись? Нажмите «Отменить» внизу слева")

            closeButton
        }
        .padding(.leading, DS.Spacing.s)
        .padding(.trailing, DS.Spacing.xs)
        .padding(.vertical, DS.Spacing.s)
        .glassEffect(
            .regular.tint(DS.Palette.background.opacity(0.6)),
            in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        )
        .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
    }

    /// The undo button's own symbol, so the words point at the button.
    private var undoGlyph: Text {
        Text(Image(systemName: "arrow.uturn.backward"))
            .fontWeight(.heavy)
            .foregroundStyle(DS.Palette.textPrimary)
    }

    private var icon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(hint.swatch.gradient.opacity(0.14))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hint.swatch.glow.opacity(0.16), lineWidth: 1)
            DSGlyphView(glyph: .trash, size: 20, weight: 0.1, style: hint.swatch.gradient)
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(DS.Palette.textPrimary.opacity(0.07)))
                .padding(4)
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
        .accessibilityLabel("Понятно")
    }
}

/// Soft rings rippling out of the undo button while the hint points at it.
struct SwipeUndoPulse: View {
    let swatch: DS.Swatch

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Circle()
                .strokeBorder(swatch.gradient, lineWidth: 2)
                .padding(-3)
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    ring(phase: (t / 1.6).truncatingRemainder(dividingBy: 1))
                    ring(phase: (t / 1.6 + 0.5).truncatingRemainder(dividingBy: 1))
                }
            }
        }
    }

    private func ring(phase: Double) -> some View {
        Circle()
            .strokeBorder(swatch.gradient, lineWidth: 2)
            .scaleEffect(1 + 0.55 * phase)
            .opacity(0.9 * (1 - phase))
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        SwipeTrashHintView(hint: .photos) {}
        SwipeTrashHintView(hint: .videos) {}
        Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 18, weight: .bold, design: .rounded))
            .frame(width: 40, height: 40)
            .glassEffect(.regular, in: .circle)
            .overlay { SwipeUndoPulse(swatch: .ocean).allowsHitTesting(false) }
    }
    .padding(DS.Spacing.l)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
