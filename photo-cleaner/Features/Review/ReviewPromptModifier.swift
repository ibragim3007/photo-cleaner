import StoreKit
import SwiftUI

extension View {
    /// «Нравится ли вам CleanMe?» after a cleanup: «Да» leads to the system rating sheet, «Не очень» to
    /// the feedback one. `isCalm`: the screen is in front with nothing over it and nothing to open.
    func reviewPrompt(isCalm: Bool) -> some View {
        modifier(ReviewPromptModifier(isCalm: isCalm))
    }
}

private struct ReviewPromptModifier: ViewModifier {
    let isCalm: Bool

    @State private var asks = false
    @State private var answer: ReviewPrompt.Answer?
    @State private var showsFeedback = false
    @State private var toast: DSToastMessage?
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content
            .task(id: isCalm) {
                guard isCalm, !asks, !showsFeedback else { return }
                // Home settles first and shows its new figure.
                do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                guard ReviewPrompt.shared.claim() else { return }
                ReviewAnalytics.shown()
                answer = nil
                present(true)
            }
            .fullScreenCover(isPresented: $asks, onDismiss: followUp) {
                ReviewQuestionView { picked in
                    answer = picked
                    ReviewPrompt.shared.record(picked)
                    ReviewAnalytics.answered(picked)
                    present(false)
                }
                .presentationBackground(.clear)
            }
            .sheet(isPresented: $showsFeedback) {
                FeedbackSheet { reasons, text in
                    ReviewAnalytics.feedback(reasons, text: text)
                    DSHaptics.shared.play(.save)
                    showsFeedback = false
                    toast = DSToastMessage(symbol: "heart.fill", text: String(localized: "Thanks, we'll read it"), swatch: .ocean)
                }
            }
            .dsToast($toast)
    }

    /// The card animates itself: the cover's own slide is off.
    private func present(_ isPresented: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { asks = isPresented }
    }

    private func followUp() {
        switch answer {
        case .yes: requestReview()
        case .no: showsFeedback = true
        case .later, nil: break
        }
    }
}
