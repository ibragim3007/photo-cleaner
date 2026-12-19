import SwiftUI

/// Data for a short confirmation banner.
struct DSToastMessage: Identifiable, Equatable {
    /// A quiet text button on the trailing edge of the banner (e.g. «Открыть»).
    struct Action {
        let title: String
        let perform: () -> Void
    }

    let id = UUID()
    let symbol: String
    let text: String
    var swatch: DS.Swatch = .ocean
    var action: Action?
    /// Banners with the same key replace each other in place — no new slide-in,
    /// just fresh text and a fresh timer. Keeps rapid repeats (swipe after swipe) calm.
    var key: String?

    static func == (lhs: DSToastMessage, rhs: DSToastMessage) -> Bool { lhs.id == rhs.id }

    /// A banner with a button stays a beat longer, so there's time to reach it.
    var duration: Duration { action == nil ? .seconds(2.2) : .seconds(3) }

    /// What decides whether a new banner slides in or updates the one on screen.
    var presentationID: String { key ?? id.uuidString }
}

/// Flat surface capsule that slides in from the top, then hides itself.
/// With an action it's a slim single line: small glyph, text, a quiet tinted «Открыть».
struct DSToast: View {
    let message: DSToastMessage
    var onAction: () -> Void = {}

    var body: some View {
        if let action = message.action {
            compact(action)
        } else {
            regular
        }
    }

    // MARK: Regular

    private var regular: some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: message.symbol)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(message.swatch.onFill)
                .frame(width: 28, height: 28)
                .background(Circle().fill(message.swatch.fill))

            label
        }
        .padding(.leading, DS.Spacing.xs)
        .padding(.trailing, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xs)
        .background(ToastBackground())
        .padding(.horizontal, DS.Spacing.screen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }

    // MARK: Compact (with action)

    private func compact(_ action: DSToastMessage.Action) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: message.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(message.swatch.ink)
                label
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isStaticText)

            Capsule()
                .fill(DS.Palette.hairline)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 2)

            Button(action: onAction) {
                Text(action.title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(message.swatch.ink)
                    .padding(.vertical, DS.Spacing.xs)
                    .contentShape(.rect)
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .background(ToastBackground())
        .padding(.horizontal, DS.Spacing.screen)
    }

    private var label: some View {
        Text(message.text)
            .dsFont(DS.Typography.callout)
            .fontWeight(.semibold)
            .foregroundStyle(DS.Palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .contentTransition(.opacity)
    }
}

/// Opaque surface capsule with a `stroke` edge: readable over photos, and the edge
/// separates it from a same-colored list underneath without a shadow.
private struct ToastBackground: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Capsule()
            .fill(DS.Palette.surface)
            .overlay(Capsule().strokeBorder(DS.Palette.stroke, lineWidth: 1 / displayScale))
    }
}

extension View {
    /// Shows `message` at the top for a couple of seconds, then clears it.
    /// A banner with an action takes taps and can be flicked away upward.
    func dsToast(_ message: Binding<DSToastMessage?>) -> some View {
        overlay(alignment: .top) {
            ZStack {
                if let current = message.wrappedValue {
                    DSToast(message: current) {
                        DSHaptics.shared.play(.tap)
                        message.wrappedValue = nil
                        current.action?.perform()
                    }
                    .id(current.presentationID)
                    .gesture(
                        DragGesture(minimumDistance: 8).onEnded { value in
                            guard value.translation.height < -12 else { return }
                            message.wrappedValue = nil
                        }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(current.action != nil)
                    // Restarts with every message, so a same-key update gets a full new interval.
                    .task(id: current.id) {
                        try? await Task.sleep(for: current.duration)
                        guard message.wrappedValue?.id == current.id else { return }
                        message.wrappedValue = nil
                    }
                }
            }
            .padding(.top, DS.Spacing.xs)
            .animation(.smooth(duration: 0.3), value: message.wrappedValue?.presentationID)
            .animation(.smooth(duration: 0.2), value: message.wrappedValue?.text)
        }
    }
}
