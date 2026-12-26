import SwiftUI

/// The paywall over a locked action, built around what the user was about to do: the photos they
/// picked with the mark they'd get, the action itself as the headline, then what else Premium does.
///
/// Everything fits without scrolling: a shorter screen gets smaller photos. Only the largest text
/// sizes scroll. Buying and closing stay with `PaywallView`.
struct PaywallActionPage<Footer: View>: View {
    let source: PaywallSource
    let subject: PaywallSubject
    /// `nil` while the library is being measured.
    let numbers: PaywallInsights?
    /// The plan and the buy button.
    @ViewBuilder let footer: () -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photos = PaywallPhotos()
    @State private var isMarked = false

    private static var spread: CGFloat { 0.56 }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                content(photoWidth: 148)
                content(photoWidth: 124)
                content(photoWidth: 100)
                content(photoWidth: 76, isTight: true)
                content(photoWidth: 56, isTight: true)
                ScrollView { content(photoWidth: 100) }
                    .scrollIndicators(.hidden)
                    .padding(.bottom, DS.Spacing.s)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer()
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
        }
        .onAppear { photos.load(subject.samples) }
        .task { await markAll() }
    }

    private func content(photoWidth limit: CGFloat, isTight: Bool = false) -> some View {
        // Five photos at full size would run off the screen's edges.
        let photoWidth = cards.count > 3 ? min(limit, 116) : limit
        return VStack(spacing: isTight ? DS.Spacing.m : DS.Spacing.xl) {
            if !cards.isEmpty {
                PaywallPhotoFan(cards: cards, width: photoWidth, spread: Self.spread, tilt: 7, isMarked: isMarked)
                    // The fan grows to both sides in turn: an even number of photos leans to one.
                    .offset(x: cards.count.isMultiple(of: 2) ? photoWidth * Self.spread / 2 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.55), value: isMarked)
                    .frame(maxWidth: .infinity)
                    .frame(height: photoWidth * 4 / 3 + DS.Spacing.m)
                    .dsAppear(index: 0)
            }
            heading
                .dsAppear(index: 1)
            // Its place is held while the library is being measured.
            PaywallBenefits(numbers: numbers ?? PaywallInsights())
                .opacity(numbers == nil ? 0 : 1)
                .animation(DS.Motion.standard, value: numbers == nil)
                .dsAppear(index: 2)
        }
        .padding(.horizontal, DS.Spacing.screen)
        // Clear of the cross in the corner.
        .padding(.top, isTight ? DS.Spacing.m : DS.Spacing.xxl)
        .padding(.bottom, isTight ? DS.Spacing.s : DS.Spacing.l)
    }

    // MARK: Photos

    private var cards: [PaywallPhotoFan.Card] {
        photos.available(subject.samples).enumerated().map { index, sample in
            .init(id: index, image: photos.images[sample.picture], mark: mark, isVideo: subject.isVideo)
        }
    }

    /// What Premium would do with the photos; none when they just wait to be sorted.
    private var mark: PaywallPhotoTile.Mark? {
        switch source {
        case .junkDelete, .similarDelete, .tournamentDelete, .videoDelete: .delete
        case .compress: subject.removesMotion ? .still : .compress
        default: nil
        }
    }

    /// The marks land once the photos are in place.
    private func markAll() async {
        guard mark != nil, !isMarked else { return }
        try? await Task.sleep(for: .seconds(reduceMotion ? 0 : 0.6))
        guard !Task.isCancelled else { return }
        isMarked = true
        if !reduceMotion { DSHaptics.shared.play(.tap) }
    }

    // MARK: Heading

    private var heading: some View {
        VStack(spacing: DS.Spacing.xxs) {
            reason
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textSecondary)
            headline
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Why the paywall is up.
    private var reason: Text {
        switch source {
        case .junkDelete, .similarDelete, .tournamentDelete, .videoDelete:
            Text("Already picked, one step left")
        case .dailyLimit, .dailyDone, .videoLimit, .videoDone:
            Text("Today's limit is used up")
        case .period:
            Text("Any week, any month")
        case .similar:
            Text("\(subject.count) more similar photos are locked")
        case .compress:
            CompressCredits.shared.balance > 0
                ? Text("Free compressions left: \(CompressCredits.shared.balance)")
                : Text("No free compressions left today")
        case .home, .launch, .onboarding:
            Text("CleanMe Premium")
        }
    }

    /// The action itself, with the user's own numbers.
    private var headline: Text {
        let count = subject.count
        let amount = Text(DS.Format.bytes(subject.bytes)).foregroundStyle(DS.Palette.accentInk)
        let isNamed = subject.isWorthNaming
        switch source {
        case .videoDelete:
            return isNamed ? Text("Delete \(count) videos and get back \(amount)") : Text("Delete \(count) videos")
        case .junkDelete, .similarDelete, .tournamentDelete:
            return isNamed ? Text("Delete \(count) photos and get back \(amount)") : Text("Delete \(count) photos")
        case .dailyLimit, .dailyDone:
            return Text("\(count) photos still to sort")
        case .videoLimit, .videoDone:
            return Text("\(count) videos still to sort")
        case .period:
            let period = Text(subject.period ?? "").foregroundStyle(DS.Palette.accentInk)
            return count > 0 ? Text("\(period): \(count) photos to sort") : Text("\(period) opens with Premium")
        case .similar:
            return isNamed ? Text("Get back \(amount) more from similar photos") : Text("The other groups are locked")
        case .compress:
            guard isNamed else { return Text("Compress photos and videos without limits") }
            if subject.removesMotion { return Text("Remove motion from \(count) photos and get back \(amount)") }
            return subject.isVideo
                ? Text("Compress \(count) videos and get back \(amount)")
                : Text("Compress \(count) photos and get back \(amount)")
        case .home, .launch, .onboarding:
            return Text("Clean without limits")
        }
    }
}

#if DEBUG
#Preview("Мусорные фото") {
    PaywallView(source: .junkDelete, subject: .demo(for: .junkDelete), insights: .onboardingDemo, previewOffer: .demo)
}

#Preview("Месяц · тёмная") {
    PaywallView(source: .period, subject: .demo(for: .period), insights: .onboardingDemo, previewOffer: .demo)
        .preferredColorScheme(.dark)
}

#Preview("Сжатие") {
    PaywallView(source: .compress, subject: .demo(for: .compress), insights: .onboardingDemo, previewOffer: .demo)
}
#endif
