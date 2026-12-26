import StoreKit
import SwiftUI

/// Settings: the way to the statistics, preferences, legal links, rating and account
/// deletion. Quiet and list-like.
struct SettingsScreen: View {
    /// Only a signal that something was freed; the figures come from `CleanupStats`.
    @AppStorage(CleanupProgress.key) private var freedBytes = 0
    @State private var stats = CleanupStats.read()
    @State private var achievements = AchievementProgress.read()
    @State private var showsStatistics = false
    @State private var toast: DSToastMessage?
    @State private var confirmsDeletion = false
    @State private var vaultLock = VaultLock.shared
    @State private var revealsVault = false
    @State private var showsSwipes = false
    @State private var premium = PremiumAccess.shared
    @State private var isRestoring = false
    /// How the last restore ended; stays in the row, since an error can take two lines.
    @State private var restoreNote: String?

    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                group {
                    Button {
                        DSHaptics.shared.play(.tap)
                        showsStatistics = true
                    } label: {
                        StatisticsSummaryCard(stats: stats, progress: achievements, isVaultHidden: vaultLock.isHidden)
                            .foregroundStyle(DS.Palette.textPrimary)
                    }
                    .buttonStyle(SettingsRowButtonStyle())
                }
                .dsAppear(index: 0)

                group {
                    row("hand.draw.fill", swatch: .ocean, title: "Swipes") { showsSwipes = true }
                    divider
                    vaultRow
                    divider
                    row("globe", swatch: .grape, title: "Language", value: currentLanguage, trailing: .external) {
                        openLanguageSettings()
                    }
                    divider
                    // For everyone, not only with Premium on: a failed payment turns it off,
                    // and this is where it gets fixed.
                    row("creditcard.fill", swatch: .amber, title: "Manage Subscription") {
                        manageSubscription()
                    }
                    divider
                    restoreRow
                }
                .dsAppear(index: 1)

                rateCard
                    .dsAppear(index: 2)

                group {
                    row("envelope.fill", swatch: .ocean, title: "Contact Support", trailing: .external) {
                        writeToSupport(AppLinks.supportEmail)
                    }
                    divider
                    row("hand.raised.fill", swatch: .lagoon, title: "Privacy Policy", trailing: .external) {
                        open(AppLinks.privacy)
                    }
                    divider
                    row("doc.text.fill", swatch: .sky, title: "Terms of Use", trailing: .external) {
                        open(AppLinks.terms)
                    }
                }
                .dsAppear(index: 3)

                group {
                    row("trash.fill", swatch: .delete, title: "Delete Account", isDestructive: true, trailing: .none) {
                        confirmsDeletion = true
                    }
                }
                .dsAppear(index: 4)

                footer
                    .dsAppear(index: 5)
            }
            .padding(.top, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .dsToast($toast)
        .sheet(isPresented: $confirmsDeletion) {
            DeleteAccountSheet {
                confirmsDeletion = false
                DSHaptics.shared.play(.delete)
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    AppAccount.deleteAll()
                }
            }
        }
        .navigationDestination(isPresented: $showsStatistics) { StatisticsScreen() }
        .navigationDestination(isPresented: $showsSwipes) { SwipeGesturesScreen() }
        .sheet(isPresented: $revealsVault) {
            VaultRevealSheet {
                revealsVault = false
                showVault()
            }
        }
        .onAppear {
            vaultLock.refresh()
            readStatistics()
        }
        .onChange(of: freedBytes, readStatistics)
    }

    private func readStatistics() {
        stats = CleanupStats.read()
        achievements = AchievementProgress.read()
    }

    // MARK: Vault

    /// «Сейф на главном»: off hides the tile right away; on asks for the code first.
    private var vaultRow: some View {
        HStack(spacing: DS.Spacing.s) {
            DSIconBadge(systemName: "lock.fill", tint: DS.Swatch.vault.ink)

            VStack(alignment: .leading, spacing: 2) {
                Text("Vault on Home Screen")
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(vaultRowDetail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }

            Spacer(minLength: DS.Spacing.xs)

            DSToggle(
                isOn: Binding(get: { !vaultLock.isHidden }, set: setVaultShown),
                swatch: .vault,
                accessibilityLabel: String(localized: "Vault on Home Screen")
            )
        }
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.s)
        .frame(minHeight: 60)
        .animation(DS.Motion.standard, value: vaultLock.isHidden)
    }

    private var vaultRowDetail: String {
        if !vaultLock.isHidden { return String(localized: "Touch and hold the vault card on the Home screen to hide it") }
        return vaultLock.isSetUp ? String(localized: "Hidden · bring back with passcode") : String(localized: "Hidden from the Home screen")
    }

    private func setVaultShown(_ shown: Bool) {
        guard shown else {
            DSHaptics.shared.play(.save)
            withAnimation(DS.Motion.standard) { vaultLock.hide() }
            toast = DSToastMessage(symbol: "eye.slash.fill", text: String(localized: "Vault hidden from the Home screen"), swatch: .vault)
            return
        }
        // No code yet — nothing to guard, so no reason to ask.
        if vaultLock.isSetUp {
            DSHaptics.shared.play(.tap)
            revealsVault = true
        } else {
            showVault()
        }
    }

    private func showVault() {
        Task {
            // The sheet goes down first, so the switch is seen flipping on.
            if vaultLock.isSetUp { try? await Task.sleep(for: .milliseconds(380)) }
            DSHaptics.shared.play(.keep)
            withAnimation(.spring(response: 0.34, dampingFraction: 0.68)) { vaultLock.reveal() }
            toast = DSToastMessage(symbol: "lock.fill", text: String(localized: "Vault is back on the Home screen"), swatch: .vault)
        }
    }

    // MARK: Restore purchases

    /// Premium bought earlier on this Apple Account comes back; the outcome shows under the title.
    private var restoreRow: some View {
        Button(action: restorePurchases) {
            HStack(spacing: DS.Spacing.s) {
                DSIconBadge(systemName: "arrow.clockwise", tint: DS.Swatch.keep.ink)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Restore Purchases")
                        .dsFont(DS.Typography.body)
                        .foregroundStyle(DS.Palette.textPrimary)
                    if let restoreNote {
                        Text(restoreNote)
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }

                Spacer(minLength: DS.Spacing.xs)

                if isRestoring { ProgressView() }
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
        .disabled(isRestoring)
        .animation(DS.Motion.standard, value: restoreNote)
    }

    private func restorePurchases() {
        guard !isRestoring else { return }
        DSHaptics.shared.play(.tap)
        isRestoring = true
        restoreNote = nil
        Task {
            let outcome = await premium.restore()
            isRestoring = false
            switch outcome {
            case .unlocked:
                DSHaptics.shared.play(.save)
                restoreNote = String(localized: "Premium is active")
            case .nothingFound:
                restoreNote = String(localized: "No purchases found")
            case .failed(let message):
                restoreNote = message
            }
            if let restoreNote { AccessibilityNotification.Announcement(restoreNote).post() }
        }
    }

    // MARK: Rate

    /// «Оценить приложение» — the one accent on the screen: solid gold with a sweeping shine.
    private var rateCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return Button {
            DSHaptics.shared.play(.tap)
            rate()
        } label: {
            HStack(spacing: DS.Spacing.s) {
                DSIconBadge(systemName: "star.fill", tint: .white)

                Text("Rate the App")
                    .dsFont(DS.Typography.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)

                Spacer(minLength: DS.Spacing.xs)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs)
            .frame(minHeight: 60)
            .background(shape.fill(DS.Swatch.gold.fill))
            .overlay { DSShine(sweep: 1.2, rest: 2.4).clipShape(shape) }
            .contentShape(shape)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .padding(.horizontal, DS.Spacing.screen)
        .accessibilityLabel("Rate the App")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Rows

    private enum Trailing { case chevron, external, none }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            .dsSurface(radius: DS.Radius.l)
            .padding(.horizontal, DS.Spacing.screen)
    }

    private var divider: some View {
        Rectangle()
            .fill(DS.Palette.hairline)
            .frame(height: 1)
            .padding(.leading, DS.Spacing.m + DS.Size.iconBadge + DS.Spacing.s)
    }

    private func row(
        _ systemName: String,
        swatch: DS.Swatch,
        title: LocalizedStringKey,
        value: String? = nil,
        isDestructive: Bool = false,
        trailing: Trailing = .chevron,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            HStack(spacing: DS.Spacing.s) {
                DSIconBadge(systemName: systemName, tint: swatch.ink)

                Text(title)
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(isDestructive ? DS.Palette.Tint.delete : DS.Palette.textPrimary)

                Spacer(minLength: DS.Spacing.xs)

                if let value {
                    Text(value)
                        .dsFont(DS.Typography.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .lineLimit(1)
                }

                switch trailing {
                case .chevron:
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Palette.textTertiary)
                case .external:
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.Palette.textTertiary)
                case .none:
                    EmptyView()
                }
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: DS.Spacing.xs) {
            Image("BrandMark")
                .resizable()
                .scaledToFill()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 28 * 0.26, style: .continuous))
                .accessibilityHidden(true)
            Text("CleanMe · \(AppLinks.version)")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, DS.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func rate() {
        if let url = AppLinks.writeReview {
            openURL(url)
        } else {
            requestReview()
        }
    }

    /// The language the app runs in, named in itself: «English», «Русский».
    private var currentLanguage: String? {
        guard let code = Bundle.main.preferredLocalizations.first else { return nil }
        let locale = Locale(identifier: code)
        return locale.localizedString(forLanguageCode: code)?.capitalized(with: locale)
    }

    /// iOS keeps the per-app language on the app's own page in Settings (shown once the app
    /// has more than one localization), so the row leads there.
    private func openLanguageSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    /// The App Store's sheet over the app: change the plan or cancel. Without it, the same page
    /// in the App Store.
    private func manageSubscription() {
        Task {
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            do {
                guard let scene else { throw StoreKitError.unknown }
                try await AppStore.showManageSubscriptions(in: scene)
            } catch {
                if let url = AppLinks.subscriptions { openURL(url) }
            }
        }
    }

    /// Opens a letter in the mail app. Without one, copies the address instead.
    private func writeToSupport(_ email: String) {
        guard let url = AppLinks.supportMail(to: email) else { return }
        openURL(url) { accepted in
            guard !accepted else { return }
            UIPasteboard.general.string = email
            toast = DSToastMessage(symbol: "doc.on.doc.fill", text: String(localized: "Support email copied"))
        }
    }

    private func open(_ url: URL?) {
        if let url {
            openURL(url)
        } else {
            toast = DSToastMessage(symbol: "clock.fill", text: String(localized: "The document is coming soon"))
        }
    }
}

/// Full-width row press: a flat pressed fill instead of a scale.
private struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? DS.Palette.surfacePressed : Color.clear)
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
    }
}

// MARK: - Delete confirmation

/// Spells out what deleting the account does before it happens. With something in the vault
/// it takes two more steps: a warning that the vault goes too, then the vault's code.
private struct DeleteAccountSheet: View {
    private enum Step { case account, vault, code }

    let onConfirm: () -> Void

    @State private var step = Step.account
    @State private var height: CGFloat = 420
    @State private var isConfirmed = false
    @State private var library = VaultLibrary.shared
    @State private var lock = VaultLock.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            switch step {
            case .account:
                warning(
                    symbol: "trash.fill",
                    title: "Delete Account?",
                    message: "We'll erase your progress, cleanup history and settings on this iPhone. Photos and videos in your library will stay put.",
                    confirm: "Delete",
                    action: confirmAccount
                )
                .transition(stepTransition)
            case .vault:
                warning(
                    symbol: "lock.fill",
                    title: "Your vault will be erased too",
                    message: "Inside: \(String(localized: "\(library.storedCount) files")). Everything will be erased forever and can't be recovered. If you need something, restore it to your library first.",
                    confirm: "Erase Vault and Delete",
                    action: confirmVault
                )
                .transition(stepTransition)
            case .code:
                codeCheck
                    .transition(stepTransition)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: step)
        .presentationDetents(step == .code ? [.large] : [.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
        .interactiveDismissDisabled(isConfirmed)
        .onAppear {
            library.refreshCount()
            lock.refresh()
        }
    }

    // MARK: Steps

    private func confirmAccount() {
        // The share extension may have added something since the sheet opened.
        library.refreshCount()
        lock.refresh()
        if library.storedCount > 0 {
            DSHaptics.shared.play(.tap)
            step = .vault
        } else {
            confirm()
        }
    }

    private func confirmVault() {
        guard lock.isSetUp else { return confirm() }
        DSHaptics.shared.play(.tap)
        step = .code
    }

    private func confirm() {
        guard !isConfirmed else { return }
        isConfirmed = true
        onConfirm()
    }

    /// The dots go green before the sheet leaves.
    private func codeAccepted() {
        guard !isConfirmed else { return }
        isConfirmed = true
        Task {
            try? await Task.sleep(for: .milliseconds(520))
            onConfirm()
        }
    }

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private func warning(
        symbol: String,
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        confirm: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: DS.Spacing.l) {
            DSIconBadge(systemName: symbol, tint: DS.Swatch.delete.ink, size: .large)
                .padding(.top, DS.Spacing.xs)

            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(message)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: DS.Spacing.s) {
                Button(confirm, action: action)
                    .buttonStyle(.dsDestructiveSolid)
                Button("Cancel") { dismiss() }
                    .buttonStyle(.dsPlain)
            }
            .padding(.top, DS.Spacing.xs)
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.m)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }

    private var codeCheck: some View {
        VStack(spacing: DS.Spacing.xl) {
            VaultSheetCloseButton { dismiss() }

            Spacer(minLength: 0)

            VaultCodeCheck(
                title: String(localized: "Vault passcode"),
                prompt: String(localized: "Once you enter it, the vault and your account will be deleted"),
                reason: "",
                allowsBiometrics: false,
                onVerified: codeAccepted
            )

            Spacer(minLength: 0)

            Button("Forgot Passcode?") {
                Task {
                    guard await lock.verifyOwner(reason: String(localized: "Confirm it's you to erase the vault and delete your account")) else { return }
                    codeAccepted()
                }
            }
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
        }
        .disabled(isConfirmed)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.m)
    }
}

#Preview("Settings — Light") {
    NavigationStack { SettingsScreen() }
}

#Preview("Settings — Dark") {
    NavigationStack { SettingsScreen() }
        .preferredColorScheme(.dark)
}
