import SwiftUI
import UIKit

extension View {
    /// Turns off the system "swipe back" gestures — both the left-edge swipe and
    /// the iOS 26 full-screen content swipe — while this view is on screen.
    /// Use on screens whose own horizontal gestures would fight with navigation.
    /// The back button keeps working.
    func disablesSwipeBack(_ isDisabled: Bool = true) -> some View {
        background {
            SwipeBackBlocker(isDisabled: isDisabled)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

private struct SwipeBackBlocker: UIViewControllerRepresentable {
    let isDisabled: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.isDisabled = isDisabled
    }

    /// Invisible child controller: finds the enclosing navigation controller and
    /// toggles its pop gestures for as long as the screen is visible.
    final class Controller: UIViewController {
        var isDisabled = true {
            didSet {
                guard isVisible, oldValue != isDisabled else { return }
                apply(disabled: isDisabled)
            }
        }

        private var isVisible = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isVisible = true
            apply(disabled: isDisabled)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            isVisible = false
            // Restore for the next screen (pushed detail or the one we pop back to).
            apply(disabled: false)
        }

        private func apply(disabled: Bool) {
            guard let navigationController else { return }
            navigationController.interactivePopGestureRecognizer?.isEnabled = !disabled
            navigationController.interactiveContentPopGestureRecognizer?.isEnabled = !disabled
        }
    }
}
