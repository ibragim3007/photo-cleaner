import SwiftUI

/// The question in the middle of a dimmed screen. Doesn't mention stars or the App Store:
/// rating is up to the system sheet that may follow.
struct ReviewQuestionView: View {
    /// Called once the card is gone.
    let onAnswer: (ReviewPrompt.Answer) -> Void

    @State private var isShown = false
    @State private var isAnswered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DS.Palette.scrim
                .ignoresSafeArea()
                .opacity(isShown ? 1 : 0)
                .onTapGesture { finish(.later) }
                .accessibilityHidden(true)

            card
                .scaleEffect(isShown || reduceMotion ? 1 : 0.92)
                .opacity(isShown ? 1 : 0)
                .padding(.horizontal, DS.Spacing.xl)
        }
        .onAppear {
            withAnimation(DS.Motion.standard) { isShown = true }
        }
        .accessibilityAction(.escape) { finish(.later) }
    }

    private var card: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: 400)
        .background(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous).fill(DS.Palette.sheet))
        .overlay(alignment: .topTrailing) { closeButton }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        .accessibilityAddTraits(.isModal)
    }

    private var content: some View {
        VStack(spacing: DS.Spacing.xl) {
            emblem

            VStack(spacing: DS.Spacing.xs) {
                Text("Do you like CleanMe?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Tell us how it's going. It helps us make the app better")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: DS.Spacing.xs) {
                Button("Yes, I like it") { finish(.yes) }
                    .buttonStyle(.dsPrimary)
                Button("Not really") { finish(.no) }
                    .buttonStyle(.dsSecondary)
            }
        }
        .padding(DS.Spacing.l)
        .padding(.top, DS.Spacing.m)
    }

    private var emblem: some View {
        Image("BrandMark")
            .resizable()
            .scaledToFill()
            .frame(width: DS.Size.iconBadgeLarge, height: DS.Size.iconBadgeLarge)
            .clipShape(RoundedRectangle(cornerRadius: DS.Size.iconBadgeLarge * 0.26, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                DSGlossyBadge(systemName: "heart.fill", swatch: .sunset, size: 32)
                    .offset(x: 10, y: 8)
            }
            .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button { finish(.later) } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
                .contentShape(.rect)
        }
        .buttonStyle(.dsPressable)
        .padding(DS.Spacing.xs)
        .accessibilityLabel("Close")
    }

    private func finish(_ answer: ReviewPrompt.Answer) {
        guard !isAnswered else { return }
        isAnswered = true
        DSHaptics.shared.play(.tap)
        withAnimation(.easeOut(duration: 0.2)) { isShown = false } completion: { onAnswer(answer) }
    }
}

#Preview {
    ReviewQuestionView { _ in }
}
