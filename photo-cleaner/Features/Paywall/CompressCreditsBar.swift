import SwiftUI

/// Free users' compressions above the «Сжать» button: how many are saved up as seven slots,
/// which of them this batch would use, and what to do when it asks for more.
struct CompressCreditsBar: View {
    /// Files the button would compress.
    let selected: Int
    var swatch: DS.Swatch = .grape
    /// «Снять лимит».
    let onUpgrade: () -> Void

    @State private var credits = CompressCredits.shared

    private var balance: Int { credits.balance }
    private var isOver: Bool { selected > balance }

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Text("\(balance)")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(balance)))
                .foregroundStyle(swatch.onFill)
                .frame(width: 40, height: 40)
                .dsGlossy(swatch, radius: 12)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(balance) \(DS.Format.plural(balance, "бесплатное сжатие", "бесплатных сжатия", "бесплатных сжатий"))")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                subtitle
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(isOver ? DS.Palette.Tint.amber : DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if isOver {
                Button(action: onUpgrade) {
                    HStack(spacing: 4) {
                        DSGlyphView(glyph: .gem, size: 12, weight: 0.12, style: Color.white)
                        Text(balance > 0 ? "Все" : "Премиум")
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.vertical, 7)
                    .dsGlossy(.amber, radius: 14)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
                .accessibilityLabel("Сжать все с Премиум")
                .transition(.scale.combined(with: .opacity))
            } else {
                slots
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.s)
        // Solid, not glass: it floats over the settings and has to read at a glance.
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .strokeBorder(DS.Palette.hairline, lineWidth: 1)
                }
                .shadow(color: DS.Palette.shadow, radius: 16, y: 6)
        }
        .animation(DS.Motion.standard, value: isOver)
        .animation(.snappy, value: balance)
        .onAppear { credits.refresh() }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var subtitle: some View {
        if isOver, balance > 0 {
            Text("Выбрано \(selected) — уберите \(selected - balance) или сожмите все с Премиум")
        } else if balance == 0 {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text("Следующее — \(DS.Format.countdown(to: credits.nextAt, from: context.date))")
            }
        } else if credits.isFull {
            Text("Копилка полна — новые не добавятся")
        } else {
            Text("+1 каждый день, копится до \(CompressCredits.cap)")
        }
    }

    /// Seven slots: saved ones filled, the ones this batch uses pulsing lighter.
    private var slots: some View {
        let using = min(selected, balance)
        return HStack(spacing: 3) {
            ForEach(0..<CompressCredits.cap, id: \.self) { index in
                let isSaved = index < balance
                let isUsed = isSaved && index >= balance - using
                Capsule()
                    .fill(isSaved ? AnyShapeStyle(swatch.gradient) : AnyShapeStyle(DS.Palette.textTertiary.opacity(0.25)))
                    .frame(width: 6, height: 20)
                    .phaseAnimator(isUsed ? [false, true] : [false]) { slot, on in
                        slot.opacity(isUsed ? (on ? 0.9 : 0.35) : 1)
                    } animation: { _ in .easeInOut(duration: 0.8) }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 16) {
        CompressCreditsBar(selected: 1, onUpgrade: {})
        CompressCreditsBar(selected: 12, swatch: .sky, onUpgrade: {})
    }
    .padding()
    .dsScreenBackground()
}
