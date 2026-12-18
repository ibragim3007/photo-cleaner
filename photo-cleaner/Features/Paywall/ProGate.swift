import SwiftUI

/// Free users see everything every mode finds — groups, junk, heavy videos — and swipe
/// through it. Acting on it outside «Свайп фото» (deleting, compressing) is Premium's.
///
/// Gate the action, not the screen: `ProGate.run(.junkDelete, paywall: $paywall) { … }`,
/// and give the button a `ProActionIcon` so the lock is seen before the tap.
@MainActor
enum ProGate {
    static var isOpen: Bool { PremiumAccess.shared.isPremium }

    /// Runs `action` with Premium; otherwise opens the paywall for `source`.
    static func run(_ source: PaywallSource, paywall: Binding<PaywallSource?>, action: () -> Void) {
        if isOpen {
            action()
        } else {
            DSHaptics.shared.play(.tap)
            paywall.wrappedValue = source
        }
    }
}

/// The leading icon of a Premium action: its own icon with Premium, a small gold lock without.
struct ProActionIcon<Icon: View>: View {
    var size: CGFloat = 20
    @ViewBuilder var icon: Icon

    @State private var premium = PremiumAccess.shared

    var body: some View {
        Group {
            if premium.isPremium {
                icon
            } else {
                PremiumLockBadge(size: size)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(DS.Motion.standard, value: premium.isPremium)
    }
}

extension ProActionIcon where Icon == EmptyView {
    /// Just the lock without Premium, nothing with it.
    init(size: CGFloat = 20) {
        self.size = size
        self.icon = EmptyView()
    }
}
