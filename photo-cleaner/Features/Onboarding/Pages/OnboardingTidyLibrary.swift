import SwiftUI

/// The library report when there's next to nothing to clear: praise over the user's own best
/// photos, then what the app is good for besides cleaning. An empty library gets the same page
/// without the praise, and so does a handful of photos shared through limited access:
/// what CleanMe can't see, it doesn't judge.
struct OnboardingTidyLibrary: View {
    let fileCount: Int
    /// Photos the swipes deal, screenshots included.
    let photoCount: Int
    /// Photos a tournament takes: all but the screenshots.
    let cupPhotoCount: Int
    let samples: LibraryCleanupEstimate.Samples
    var isLimited = false
    let onContinue: () -> Void

    @State private var photos = PaywallPhotos()

    private var isEmpty: Bool { fileCount == 0 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: DS.Spacing.xl) {
                        hero
                            .dsAppear(index: 0)
                        OnboardingTitle(title: title, subtitle: subtitle)
                            .padding(.horizontal, DS.Spacing.xxs)
                            .dsAppear(index: 1)
                        ideas
                            .dsAppear(index: 2)
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.vertical, DS.Spacing.l)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }

            OnboardingFooter(title: continueTitle, action: onContinue)
                .dsAppear(index: 3)
        }
        .task {
            guard !isEmpty else { return }
            photos.load(samples)
            await photos.settleBest(samples)
        }
    }

    // MARK: Hero

    @ViewBuilder
    private var hero: some View {
        if isEmpty {
            DSIconBadge(systemName: "photo.on.rectangle.angled", tint: DS.Palette.accentInk, size: .large)
                .onboardingPop(delay: 0.1)
        } else if photos.best == nil || !cards.isEmpty {
            // Their place is held while they're being picked.
            PaywallPhotoFan(cards: cards, width: 114, spread: 0.56, tilt: 7)
                .frame(height: 174)
        } else {
            // Only videos or screenshots: nothing to spread out.
            TourCheerIllustration()
        }
    }

    private var cards: [PaywallPhotoFan.Card] {
        photos.available(photos.best ?? []).prefix(5).enumerated().map { index, sample in
            .init(id: index, image: photos.images[sample.picture])
        }
    }

    // MARK: Text

    private var title: String {
        switch (isEmpty, isLimited) {
        case (true, true): String(localized: "No photos selected yet")
        case (true, false): String(localized: "A clean slate")
        case (false, true): String(localized: "These photos are in great shape")
        case (false, false): String(localized: "Your library is in great shape")
        }
    }

    private var subtitle: String {
        switch (isEmpty, isLimited) {
        case (true, true): String(localized: "You can give access to more photos in Settings anytime")
        case (true, false): String(localized: "No photos yet. Here's what will come in handy once you have some")
        case (false, true): String(localized: "CleanMe sees only the files you selected: \(fileCount)")
        case (false, false): String(localized: "\(fileCount) files and hardly any clutter. Keep it up!")
        }
    }

    /// Never promises more cards than there are.
    private var continueTitle: String {
        if photoCount == 0 { return String(localized: "Continue") }
        return photoCount < OnboardingTour.cardCount
            ? String(localized: "Try Swiping")
            : String(localized: "Try \(OnboardingTour.cardCount) Swipes")
    }

    // MARK: Ideas

    private struct Idea: Identifiable {
        let glyph: DSGlyph
        let swatch: DS.Swatch
        let title: String
        let detail: String
        var id: String { title }
    }

    private var shownIdeas: [Idea] {
        // Too few photos for the smallest cup: sharing works with any number.
        let first = isEmpty || cupPhotoCount >= CupMatch.sizes[0]
            ? Idea(
                glyph: .trophy, swatch: .sunset, title: AppMode.tournament.title,
                detail: String(localized: "Compare photos in pairs and find the best one")
            )
            : Idea(
                glyph: .share, swatch: .ocean, title: String(localized: "Best shots for friends"),
                detail: String(localized: "Share your favorites right as you swipe")
            )
        return [
            first,
            Idea(
                glyph: .star, swatch: .gold, title: String(localized: "Albums"),
                detail: String(localized: "Sort your favorite photos with a swipe")
            ),
            Idea(
                glyph: .lock, swatch: .grape, title: String(localized: "Vault"),
                detail: String(localized: "Keep private photos behind a passcode")
            ),
        ]
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            Text("More than cleaning")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(shownIdeas) { idea in
                HStack(spacing: DS.Spacing.s) {
                    OnboardingIconBadge(icon: .glyph(idea.glyph), swatch: idea.swatch, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(idea.detail)
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
    }
}

#Preview("Tidy") {
    OnboardingTidyLibrary(
        fileCount: 214, photoCount: 190, cupPhotoCount: 180, samples: LibraryCleanupEstimate.demo.samples
    ) {}
    .background(OnboardingBackground())
}

#Preview("Empty") {
    OnboardingTidyLibrary(fileCount: 0, photoCount: 0, cupPhotoCount: 0, samples: .init()) {}
        .background(OnboardingBackground())
}
