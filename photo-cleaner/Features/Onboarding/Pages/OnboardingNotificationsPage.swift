import SwiftUI
import UserNotifications

/// Last step, after Premium: notification permission, with a ringing bell and sample banners.
struct OnboardingNotificationsPage: View {
    let onContinue: () -> Void

    @State private var status: UNAuthorizationStatus?
    @State private var isRequesting = false
    /// Sample banners — the user's real numbers when the library can be measured in time.
    /// Starts from what the photos step already measured, so the stack is on screen right away.
    @State private var banners: [Banner] = Self.prefetched ?? Self.fallback

    /// Measuring started early, on the photos step, the moment access is granted.
    @MainActor private static var prefetch: Task<[Banner], Never>?
    @MainActor private static var prefetched: [Banner]?

    /// Starts measuring the library for the sample banners ahead of this step.
    @MainActor static func prefetchBanners() {
        guard prefetch == nil else { return }
        prefetch = Task {
            let banners = await loadBanners()
            prefetched = banners
            return banners
        }
    }

    private struct Banner: Identifiable {
        let id: String
        let title: String
        let text: String
        let time: String
    }

    /// Shown when there's no photo access or nothing worth a tip yet.
    private static let fallback: [Banner] = [
        Banner(id: "videos", title: "Можно освободить 1,8\u{00A0}ГБ", text: "6 видео занимают больше всего места", time: "сейчас"),
        // No number here: it may sit next to the user's real ones.
        Banner(id: "deleted", title: "Место ещё не вернулось", text: "Очистите «Недавно удалённые»", time: "завтра"),
    ]

    private var canAsk: Bool { status == .notDetermined }

    var body: some View {
        VStack(spacing: 0) {
            OnboardingTitle(title: "Предупредим, пока память не кончилась")
                .onboardingHeading()
                .dsAppear(index: 1)

            OnboardingHero(designSize: CGSize(width: 350, height: 330)) { hero }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.vertical, DS.Spacing.l)
                .frame(maxHeight: .infinity)

            OnboardingFooter(
                title: canAsk || status == nil ? "Включить уведомления" : "Продолжить",
                swatch: .grape,
                isBusy: isRequesting,
                action: enable
            ) {
                if canAsk {
                    Button("Не сейчас", action: onContinue)
                        .dsFont(DS.Typography.button)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .buttonStyle(DSPressableButtonStyle())
                        .transition(.opacity)
                }
            }
            .dsAppear(index: 3)
        }
        .animation(DS.Motion.standard, value: status)
        .task {
            status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
        .task {
            guard Self.prefetched == nil else { return }
            // Not measured yet: the samples are already up, the real numbers swap in when ready.
            let real = await (Self.prefetch ?? Task { await Self.loadBanners() }).value
            withAnimation(DS.Motion.standard) { banners = real }
        }
    }

    /// Real tips from the library, or the samples if measuring takes too long.
    private static func loadBanners() async -> [Banner] {
        let tips = await withTaskGroup(of: [CleanupTip]?.self) { group in
            group.addTask { await CleanupNotifier.currentTips() }
            group.addTask {
                try? await Task.sleep(for: .seconds(1.2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let tips, !tips.isEmpty else { return Self.fallback }
        let real = tips.enumerated().map { index, tip in
            Banner(id: tip.kind.rawValue, title: tip.title, text: tip.body, time: index == 0 ? "сейчас" : "завтра")
        }
        // One real tip + one sample on another topic keeps the stack looking full.
        guard real.count == 1 else { return real }
        return real + [tips[0].kind == .recentlyDeleted ? Self.fallback[0] : Self.fallback[1]]
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: DS.Spacing.l) {
            RingingBell()
                .onboardingPop(delay: 0.05, from: 0.5)

            VStack(spacing: DS.Spacing.xs) {
                // By position, so late real numbers swap the text in place instead of re-dropping.
                ForEach(Array(banners.enumerated()), id: \.offset) { index, item in
                    banner(title: item.title, time: item.time, text: item.text)
                        .padding(.horizontal, index == 0 ? 0 : DS.Spacing.s)
                        .opacity(index == 0 ? 1 : 0.85)
                        .onboardingDrop(delay: index == 0 ? 0 : 0.12)
                }
            }
            // Room for two banners, so the bell doesn't jump when they land.
            .frame(minHeight: 170, alignment: .top)
        }
    }

    private func banner(title: String, time: String, text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            Image("BrandMark")
                .resizable()
                .scaledToFill()
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).fontWeight(.semibold)
                        .contentTransition(.opacity)
                    Spacer()
                    Text(time).foregroundStyle(DS.Palette.textSecondary)
                }
                .font(.system(.footnote))
                Text(text)
                    .font(.system(.subheadline))
                    .contentTransition(.opacity)
                    .lineLimit(2)
            }
            .foregroundStyle(DS.Palette.textPrimary)
        }
        .padding(.horizontal, DS.Spacing.s + 2)
        .padding(.vertical, DS.Spacing.s)
        .glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.l))
        .shadow(color: DS.Palette.shadow, radius: 16, y: 8)
    }

    // MARK: Actions

    private func enable() {
        guard !isRequesting else { return }
        guard canAsk else {
            onContinue()
            return
        }
        Task {
            isRequesting = true
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            isRequesting = false
            if granted {
                DSHaptics.shared.play(.save)
                // Plan the first tips now, not only on the next trip to the background.
                Task { await CleanupNotifier.reschedule() }
            }
            onContinue()
        }
    }
}

/// Glossy bell that rings every few seconds, with pulse rings and a badge.
private struct RingingBell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulses = false

    private let side: CGFloat = 112

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { index in
                Circle()
                    .fill(DS.Swatch.grape.glow.opacity(0.3))
                    .scaleEffect(pulses ? 1.65 : 0.85)
                    .opacity(pulses ? 0 : 0.7)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(index) * 1.2),
                        value: pulses
                    )
            }

            Circle()
                .fill(DS.Swatch.grape.gradient)
                .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center)))
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                .shadow(color: DS.Swatch.grape.glow.opacity(0.45), radius: 20, y: 12)

            Image(systemName: "bell.fill")
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.wiggle.byLayer, options: reduceMotion ? .nonRepeating : .repeat(.periodic(delay: 1.6)))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)

            Text("2")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.Swatch.delete.gradient))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .offset(x: side * 0.36, y: -side * 0.36)
                .onboardingPop(delay: 0.6)
        }
        .frame(width: side, height: side)
        .onAppear { pulses = true }
    }
}

// MARK: - Drop-in

private struct OnboardingDropModifier: ViewModifier {
    let delay: Double
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .offset(y: isVisible ? 0 : -28)
            .scaleEffect(isVisible ? 1 : 0.94)
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.75).delay(delay)) { isVisible = true }
            }
    }
}

private extension View {
    /// Slides down from above like a fresh notification banner.
    func onboardingDrop(delay: Double) -> some View {
        modifier(OnboardingDropModifier(delay: delay))
    }
}

#Preview {
    OnboardingNotificationsPage {}
        .background(OnboardingBackground())
}
