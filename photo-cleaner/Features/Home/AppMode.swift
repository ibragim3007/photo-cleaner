import SwiftUI

/// Every mode the app offers. Used as the navigation value.
enum AppMode: String, CaseIterable, Identifiable, Hashable {
    case swipePhotos
    case swipeVideos
    case compressPhotos
    case compressVideos
    case similarPhotos
    case junkPhotos

    var id: String { rawValue }

    /// Tile and navigation title — kept to two words.
    var title: String {
        switch self {
        case .swipePhotos: "Свайп фото"
        case .swipeVideos: "Свайп видео"
        case .compressPhotos: "Сжать фото"
        case .compressVideos: "Сжать видео"
        case .similarPhotos: "Похожие"
        case .junkPhotos: "Мусорные фото"
        }
    }

    /// One-line explanation for VoiceOver.
    var accessibilityHint: String {
        switch self {
        case .swipePhotos: "Свайп влево удаляет фото, вправо — оставляет, вниз — сжимает"
        case .swipeVideos: "Свайп влево удаляет видео, вправо — оставляет, вниз — сжимает"
        case .compressPhotos: "Уменьшает размер фото, оставляя их на прежних местах в галерее"
        case .compressVideos: "Уменьшает размер видео"
        case .similarPhotos: "Находит дубликаты и похожие фото и предлагает оставить лучшее"
        case .junkPhotos: "Находит размытые, тёмные и случайные снимки"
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
        }
    }

    /// Whether the mode is already implemented.
    var isAvailable: Bool { true }
}
