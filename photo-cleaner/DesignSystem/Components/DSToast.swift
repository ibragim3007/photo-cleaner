import SwiftUI

/// Data for a short confirmation banner.
struct DSToastMessage: Identifiable, Equatable {
    let id = UUID()
    let symbol: String
    let text: String
    var swatch: DS.Swatch = .ocean
}

/// Glass capsule with a glossy icon — slides in from the top, then hides itself.
struct DSToast: View {
    let message: DSToastMessage

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: message.symbol)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(message.swatch.gradient))
                .shadow(color: message.swatch.glow.opacity(0.4), radius: 6, y: 2)

            Text(message.text)
                .dsFont(DS.Typography.callout)
                .fontWeight(.semibold)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.leading, DS.Spacing.xs)
        .padding(.trailing, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xs)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

extension View {
    /// Shows `message` at the top for ~2 s, then clears it.
    func dsToast(_ message: Binding<DSToastMessage?>) -> some View {
        overlay(alignment: .top) {
            ZStack {
                if let current = message.wrappedValue {
                    DSToast(message: current)
                        .id(current.id)
                        .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
                        .task(id: current.id) {
                            try? await Task.sleep(for: .seconds(2.2))
                            guard message.wrappedValue?.id == current.id else { return }
                            message.wrappedValue = nil
                        }
                }
            }
            .padding(.top, DS.Spacing.xs)
            .allowsHitTesting(false)
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: message.wrappedValue?.id)
        }
    }
}
