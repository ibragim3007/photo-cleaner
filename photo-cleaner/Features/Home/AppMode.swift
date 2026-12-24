import SwiftUI

/// Where the root navigation goes: a mode, and for «Свайп фото» the deck to open it with.
struct AppRoute: Hashable {
    let mode: AppMode
    /// `nil` for the period picked last time.
    var period: SwipePeriod?
}

/// Every mode the app offers.
enum AppMode: String, CaseIterable, Identifiable, Hashable {
    case swipePhotos
    case swipeVideos
    case compressPhotos
    case compressVideos
    case similarPhotos
    case junkPhotos
    case livePhotos
    case tournament

    var id: String { rawValue }

    /// Tile and navigation title — kept to two words.
    var title: String {
        switch self {
        case .swipePhotos: String(localized: "Swipe Photos")
        case .swipeVideos: String(localized: "Swipe Videos")
        case .compressPhotos: String(localized: "Compress Photos")
        case .compressVideos: String(localized: "Compress Videos")
        case .similarPhotos: String(localized: "Similar")
        case .junkPhotos: String(localized: "Junk Photos")
        case .livePhotos: String(localized: "Live to Still")
        case .tournament: String(localized: "Photo Tournament")
        }
    }

    /// One-line explanation for VoiceOver.
    var accessibilityHint: String {
        switch self {
        case .swipePhotos: String(localized: "Swipe left to delete a photo, right to keep it")
        case .swipeVideos: String(localized: "Swipe left to delete a video, right to keep it")
        case .compressPhotos: String(localized: "Makes photos smaller and keeps them in the same place in your library")
        case .compressVideos: String(localized: "Makes videos smaller")
        case .similarPhotos: String(localized: "Finds duplicates and similar photos and suggests the best one to keep")
        case .junkPhotos: String(localized: "Finds blurry, dark and accidental shots")
        case .livePhotos: String(localized: "Turns Live Photos into regular photos and frees the space their video takes")
        case .tournament: String(localized: "Shows two photos at a time until the best one is left")
        }
    }

    var swatch: DS.Swatch {
        switch self {
        case .swipePhotos: .ocean
        case .swipeVideos: .sunset
        case .compressPhotos: .sky
        case .compressVideos: .grape
        case .similarPhotos: .lagoon
        case .junkPhotos: .amber
        case .livePhotos: .gold
        case .tournament: .sunset
        }
    }

    /// Text / icon color of the mode's swatch, readable on neutral surfaces in both themes.
    var tint: Color {
        switch self {
        case .swipePhotos: DS.Palette.accentInk
        case .swipeVideos: DS.Palette.Tint.sunset
        case .compressPhotos: DS.Palette.Tint.sky
        case .compressVideos: DS.Palette.Tint.grape
        case .similarPhotos: DS.Palette.Tint.lagoon
        case .junkPhotos: DS.Palette.Tint.amber
        case .livePhotos: DS.Palette.Tint.sun
        case .tournament: DS.Palette.Tint.sunset
        }
    }

    /// Whether the mode is already implemented.
    var isAvailable: Bool { true }
}
