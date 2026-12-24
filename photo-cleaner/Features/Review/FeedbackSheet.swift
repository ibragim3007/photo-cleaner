import SwiftUI

/// «Не очень»: what's wrong, in a tap or two. Common reasons as chips, one's own words below;
/// either is enough to send.
struct FeedbackSheet: View {
    let onSend: (Set<FeedbackReason>, String) -> Void

    @State private var reasons: Set<FeedbackReason> = []
    /// The last chip picked: the input asks about it.
    @State private var latest: FeedbackReason?
    @State private var text = ""
    @State private var height: CGFloat = 480
    @FocusState private var isWriting: Bool

    private var canSend: Bool {
        !reasons.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.l) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("What went wrong?")
                        .dsFont(DS.Typography.title)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Pick a reason or write your own")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)

                DSFlowLayout {
                    ForEach(FeedbackReason.allCases) { reason in
                        DSChip(title: reason.title, isOn: reasons.contains(reason)) { toggle(reason) }
                    }
                }

                input

                VStack(spacing: DS.Spacing.s) {
                    Button("Send") {
                        isWriting = false
                        onSend(reasons, text)
                    }
                    .buttonStyle(.dsPrimary)
                    .disabled(!canSend)

                    Text("Photos are never sent. Leave out personal details")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xxl)
            .padding(.bottom, DS.Spacing.m)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
    }

    private var input: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        let prompt = latest?.question ?? String(localized: "What would you change?")
        return VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
            TextField(
                "Your feedback", text: $text,
                prompt: Text(prompt).foregroundStyle(DS.Palette.textSecondary), axis: .vertical
            )
            .lineLimit(2...4)
            .dsFont(DS.Typography.body)
            .foregroundStyle(DS.Palette.textPrimary)
            .tint(DS.Palette.accent)
            .focused($isWriting)
            .onChange(of: text) { _, new in
                let clipped = ReviewAnalytics.clipped(new)
                if clipped != new { text = clipped }
            }

            // Only once the end is near.
            if text.utf16.count > ReviewAnalytics.textLimit - 50 {
                Text(verbatim: "\(text.utf16.count)/\(ReviewAnalytics.textLimit)")
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .padding(DS.Spacing.m)
        .background(shape.fill(DS.Palette.surfaceMuted))
        .overlay(shape.strokeBorder(isWriting ? DS.Palette.accent : .clear, lineWidth: DS.Line.emphasis))
        .contentShape(shape)
        .onTapGesture { isWriting = true }
        .animation(DS.Motion.press, value: isWriting)
    }

    private func toggle(_ reason: FeedbackReason) {
        if reasons.remove(reason) != nil {
            if latest == reason { latest = FeedbackReason.allCases.first(where: reasons.contains) }
        } else {
            reasons.insert(reason)
            latest = reason
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) { FeedbackSheet { _, _ in } }
}
