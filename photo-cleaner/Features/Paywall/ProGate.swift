import SwiftUI

/// Free users see everything every mode finds — groups, junk, heavy videos — and swipe
/// through it. Deleting outside «Свайп фото» is Premium's; compressing is free while
/// `CompressCredits` lasts.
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

    /// The same, for a screen where what's deleted depends on the button tapped.
    static func run(_ source: PaywallSource, on photos: [SimilarPhoto], paywall: Binding<PaywallRequest?>, action: () -> Void) {
        if isOpen {
            action()
        } else {
            DSHaptics.shared.play(.tap)
            paywall.wrappedValue = PaywallRequest(source: source, subject: PaywallSubject(photos: photos))
        }
    }
}

/// The leading icon of a Premium action: its own icon with Premium, a small gold lock without.
struct ProActionIcon<Icon: View>: View {
    var size: CGFloat = 20
    /// Overrides "locked without Premium" — e.g. free compressions still left.
    var isLocked: Bool? = nil
    @ViewBuilder var icon: Icon

    @State private var premium = PremiumAccess.shared

    var body: some View {
        Group {
            if !(isLocked ?? !premium.isPremium) {
                icon
            } else {
                PremiumLockBadge(size: size)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(DS.Motion.standard, value: isLocked ?? !premium.isPremium)
    }
}

extension ProActionIcon where Icon == EmptyView {
    /// Just the lock without Premium, nothing with it.
    init(size: CGFloat = 20, isLocked: Bool? = nil) {
        self.size = size
        self.isLocked = isLocked
        self.icon = EmptyView()
    }
}
