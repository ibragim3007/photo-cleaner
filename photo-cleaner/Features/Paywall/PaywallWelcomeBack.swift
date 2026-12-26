import SwiftUI

/// The paywall over Home, on every launch after the first and from its Premium button: a greeting, the user's best photos, the
/// same as in onboarding, and the space to free for more of them, each find with its own picture. One plan is on offer, the
/// others wait in the same sheet as in onboarding.
///
/// Everything fits without scrolling: a shorter screen gets smaller photos, then fewer rows.
/// Only the largest text sizes scroll. Buying and closing stay with `PaywallView`.
struct PaywallWelcomeBack<Footer: View>: View {
    /// `nil` while the library is being measured.
    let numbers: PaywallInsights?
    /// The figure to lead with, rounded as on Home.
    let reclaimable: Int64
    /// On launch it says hello; from Home it says what it is.
    var isGreeting = true
    /// The plan and the buy button.
    @ViewBuilder let footer: () -> Footer

    @State private var photos = PaywallPhotos()

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                content(photoWidth: 116, rows: 3)
                content(photoWidth: 104, rows: 3)
                content(photoWidth: 92, rows: 3)
                content(photoWidth: 92, rows: 2)
                content(photoWidth: 74, rows: 2, isTight: true)
                content(photoWidth: 56, rows: 2, isTight: true)
                ScrollView { content(photoWidth: 92, rows: 3) }
                    .scrollIndicators(.hidden)
                    .padding(.bottom, DS.Spacing.s)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer()
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
        }
        .onChange(of: numbers, initial: true) { _, numbers in
            if let numbers { photos.load(numbers.samples) }
        }
        .task(id: numbers == nil) {
            // Nothing was picked in advance, unlike in onboarding: good photos are worth a longer wait.
            if let numbers { await photos.settleBest(numbers.samples, after: 6) }
        }
    }

    private func content(photoWidth: CGFloat, rows: Int, isTight: Bool = false) -> some View {
        VStack(spacing: isTight ? DS.Spacing.s : DS.Spacing.l) {
            // Their place is held while they're being picked.
            if photos.best == nil || !cards.isEmpty {
                PaywallPhotoFan(cards: cards, width: photoWidth, spread: 0.56, tilt: 7)
                    .frame(maxWidth: .infinity)
                    .frame(height: photoWidth * 4 / 3 + DS.Spacing.m)
            }
            heading
            finds(rows: rows)
        }
        .padding(.horizontal, DS.Spacing.screen)
        // Clear of the cross in the corner.
        .padding(.top, isTight ? DS.Spacing.m : DS.Spacing.xl)
        .padding(.bottom, isTight ? DS.Spacing.s : DS.Spacing.m)
    }

    /// The best photos, or blank ones until they're known. An odd number, so the fan is even.
    private var cards: [PaywallPhotoFan.Card] {
        guard let best = photos.best else { return (0..<5).map { .init(id: $0, image: nil) } }
        let shown = photos.available(best).prefix(5)
        return shown.prefix(shown.count.isMultiple(of: 2) ? max(0, shown.count - 1) : shown.count).enumerated().map { index, sample in
            .init(id: index, image: photos.images[sample.picture])
        }
    }

    private var heading: some View {
        VStack(spacing: DS.Spacing.xxs) {
            Text(isGreeting ? "Welcome back!" : "CleanMe Premium")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textSecondary)
            Group {
                if let numbers {
                    if numbers.hasFindings {
                        let amount = Text(DS.Format.bytes(reclaimable)).foregroundStyle(DS.Palette.accentInk)
                        if photos.best?.isEmpty == true {
                            Text("You can free up \(amount)")
                        } else {
                            Text("Free up \(amount) for more moments like these")
                        }
                    } else {
                        Text("Clean without limits")
                    }
                } else {
                    Text("Looking through your library")
                }
            }
            .dsFont(DS.Typography.display)
            .foregroundStyle(DS.Palette.textPrimary)
            .contentTransition(.opacity)
            .accessibilityAddTraits(.isHeader)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Finds

    @ViewBuilder
    private func finds(rows limit: Int) -> some View {
        if let numbers, !numbers.hasFindings {
            PaywallBenefits(numbers: numbers)
        } else {
            VStack(spacing: DS.Spacing.s) {
                if let numbers {
                    let categories = numbers.categories
                    // What doesn't get a row of its own shares the last one, so they add up.
                    let own = categories.count > limit ? limit - 1 : categories.count
                    ForEach(categories.prefix(own)) { category in
                        row(
                            category, sample: photos.available(numbers.samples(for: category.kind)).first,
                            title: category.title, detail: category.detail, bytes: category.bytes
                        )
                    }
                    let rest = Array(categories.dropFirst(own))
                    if let first = rest.first {
                        row(
                            first, sample: photos.available(numbers.samples(for: first.kind)).first,
                            title: String(localized: "And more"),
                            detail: rest.prefix(2).map(\.title).formatted(.list(type: .and, width: .narrow).locale(DS.Format.locale)),
                            bytes: rest.reduce(0) { $0 + $1.bytes }
                        )
                    }
                } else {
                    ForEach(0..<limit, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                            .fill(DS.Palette.surfaceMuted)
                            .frame(height: Self.thumbnail)
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(DS.Spacing.s)
            .dsSurface()
        }
    }

    private static var thumbnail: CGFloat { 44 }

    private func row(
        _ category: PaywallInsights.Category, sample: LibraryCleanupEstimate.Sample?,
        title: String, detail: String, bytes: Int64
    ) -> some View {
        HStack(spacing: DS.Spacing.s) {
            picture(category, sample: sample)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: DS.Spacing.xs)
            Text(DS.Format.bytes(bytes))
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    /// The user's own find with its kind on the corner; just the kind when there's nothing to show.
    @ViewBuilder
    private func picture(_ category: PaywallInsights.Category, sample: LibraryCleanupEstimate.Sample?) -> some View {
        if let sample {
            PaywallPhotoTile(image: photos.images[sample.picture], radius: DS.Radius.s)
                .frame(width: Self.thumbnail, height: Self.thumbnail)
                .overlay(alignment: .bottomTrailing) {
                    symbol(category, size: 9)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(category.swatch.fill))
                        .padding(2)
                        .background(Circle().fill(DS.Palette.surface))
                        .offset(x: 6, y: 5)
                }
                .accessibilityHidden(true)
        } else {
            symbol(category, size: 17)
                .frame(width: Self.thumbnail, height: Self.thumbnail)
                .background(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).fill(category.swatch.fill))
                .accessibilityHidden(true)
        }
    }

    private func symbol(_ category: PaywallInsights.Category, size: CGFloat) -> some View {
        Image(systemName: category.symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(category.swatch.onFill)
    }
}

#Preview("С возвращением") {
    PaywallView(source: .launch, insights: .onboardingDemo, previewOffer: .demo)
}

#Preview("С возвращением · тёмная") {
    PaywallView(source: .launch, insights: .onboardingDemo, previewOffer: .demo)
        .preferredColorScheme(.dark)
}

#Preview("С возвращением · чистая галерея") {
    PaywallView(source: .launch, insights: .onboardingClean, previewOffer: .demo)
}
