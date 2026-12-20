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
        title: String(localized: "The photo isn't deleted\u{00A0}yet"),
        message: String(localized: "It's waiting in the trash at the bottom right. Empty it once you've checked everything.")
    )

    static let videos = SwipeTrashHint(
        storageKey: "swipeTrashHint.videos.seen",
        swatch: .sunset,
        title: String(localized: "The video isn't deleted\u{00A0}yet"),
        message: String(localized: "It's waiting in the summary at the top. Delete everything at once when you're done checking.")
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

/// Flat card that floats just above the deck's buttons.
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
                Text("\(hint.message) Made a mistake? Tap \(undoGlyph)")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hint.title). \(hint.message) Made a mistake? Tap Undo at the bottom left")

            closeButton
        }
        .padding(.leading, DS.Spacing.s)
        .padding(.trailing, DS.Spacing.xs)
        .padding(.vertical, DS.Spacing.s)
        .dsSurface(radius: DS.Radius.l)
    }

    /// The undo button's own symbol, so the words point at the button.
    private var undoGlyph: Text {
        Text(Image(systemName: "arrow.uturn.backward"))
            .fontWeight(.heavy)
            .foregroundStyle(DS.Palette.textPrimary)
    }

    private var icon: some View {
        DSGlyphView(glyph: .trash, size: 20, weight: 0.1, color: hint.swatch.ink)
            .frame(width: 38, height: 38)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.s + 2, style: .continuous)
                    .fill(hint.swatch.soft)
            )
        .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .padding(4)
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
        .accessibilityLabel("Got It")
    }
}

/// A flat ring rippling out of the undo button while the hint points at it.
struct SwipeUndoPulse: View {
    let swatch: DS.Swatch

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Circle()
                .strokeBorder(swatch.ink, lineWidth: DS.Line.emphasis)
                .padding(-3)
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ring(phase: (t / 1.6).truncatingRemainder(dividingBy: 1))
            }
        }
    }

    private func ring(phase: Double) -> some View {
        Circle()
            .strokeBorder(swatch.ink, lineWidth: DS.Line.emphasis)
            .scaleEffect(1 + 0.5 * phase)
            .opacity(1 - phase)
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        SwipeTrashHintView(hint: .photos) {}
        SwipeTrashHintView(hint: .videos) {}
        Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 18, weight: .bold, design: .rounded))
            .frame(width: 40, height: 40)
            .background(Circle().fill(DS.Palette.surface))
            .overlay { SwipeUndoPulse(swatch: .ocean).allowsHitTesting(false) }
    }
    .padding(DS.Spacing.l)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
