import SwiftUI

/// A choice among several, as a capsule: muted, or outlined in the brand blue once picked.
struct DSChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .dsFont(DS.Typography.callout)
                .fontWeight(.medium)
                .foregroundStyle(isOn ? DS.Palette.accentInk : DS.Palette.textPrimary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, DS.Spacing.xs)
                .frame(minHeight: 40)
                .background(Capsule().fill(isOn ? DS.Palette.accentSoft : DS.Palette.surfaceMuted))
                .overlay(Capsule().strokeBorder(isOn ? DS.Palette.accent : .clear, lineWidth: DS.Line.emphasis))
                .contentShape(.capsule)
        }
        .buttonStyle(DSPressableButtonStyle())
        .sensoryFeedback(.selection, trigger: isOn)
        .animation(DS.Motion.press, value: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays chips out in rows, wrapping to the next one when they don't fit.
struct DSFlowLayout: Layout {
    var spacing: CGFloat = DS.Spacing.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: widest, height: y + rowHeight), frames)
    }
}
