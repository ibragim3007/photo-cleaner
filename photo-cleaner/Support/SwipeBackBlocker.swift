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

    /// Invisible child controller: while visible (and disabled) it holds a block
    /// on the enclosing navigation controller's pop gestures.
    final class Controller: UIViewController {
        var isDisabled = true {
            didSet {
                guard oldValue != isDisabled else { return }
                refresh()
            }
        }

        private var isVisible = false
        /// The navigation controller this blocker currently holds a block on.
        private weak var blockedNavigation: UINavigationController?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isVisible = true
            refresh()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            isVisible = false
            refresh()
        }

        deinit {
            // Never leave a navigation controller blocked by a blocker that's gone.
            let navigation = blockedNavigation
            let token = ObjectIdentifier(self)
            MainActor.assumeIsolated {
                if let navigation { PopGestureBlocks.release(token, on: navigation) }
            }
        }

        private func refresh() {
            let shouldBlock = isVisible && isDisabled
            if shouldBlock, let navigationController {
                if blockedNavigation !== navigationController, let old = blockedNavigation {
                    PopGestureBlocks.release(ObjectIdentifier(self), on: old)
                }
                blockedNavigation = navigationController
                PopGestureBlocks.hold(ObjectIdentifier(self), on: navigationController)
            } else if let navigation = blockedNavigation {
                PopGestureBlocks.release(ObjectIdentifier(self), on: navigation)
                blockedNavigation = nil
            }
        }
    }
}

/// Who is blocking each navigation controller's pop gestures. SwiftUI can replace a
/// blocker while the screen stays up — the new one appears before the old one goes —
/// so the gestures come back only when no blocker holds them anymore.
@MainActor
private enum PopGestureBlocks {
    private static var holders: [ObjectIdentifier: Set<ObjectIdentifier>] = [:]

    static func hold(_ token: ObjectIdentifier, on navigation: UINavigationController) {
        holders[ObjectIdentifier(navigation), default: []].insert(token)
        apply(to: navigation)
    }

    static func release(_ token: ObjectIdentifier, on navigation: UINavigationController) {
        let key = ObjectIdentifier(navigation)
        holders[key]?.remove(token)
        if holders[key]?.isEmpty == true { holders[key] = nil }
        apply(to: navigation)
    }

    private static func apply(to navigation: UINavigationController) {
        let isBlocked = holders[ObjectIdentifier(navigation)] != nil
        navigation.interactivePopGestureRecognizer?.isEnabled = !isBlocked
        navigation.interactiveContentPopGestureRecognizer?.isEnabled = !isBlocked
    }
}
