import SwiftUI

/// Every mode the app offers. Used as the navigation value.
enum AppMode: String, CaseIterable, Identifiable, Hashable {
    case swipePhotos
    case swipeVideos
    case compressPhotos
    case compressVideos
    case similarPhotos

    var id: String { rawValue }

    /// Tile and navigation title — kept to two words.
    var title: String {
        switch self {
        case .swipePhotos: "Свайп фото"
        case .swipeVideos: "Свайп видео"
        case .compressPhotos: "Сжать фото"
        case .compressVideos: "Сжать видео"
        case .similarPhotos: "Похожие"
        }
    }

    /// One-line explanation for VoiceOver.
    var accessibilityHint: String {
        switch self {
        case .swipePhotos: "Свайп влево удаляет фото, вправо — оставляет, вниз — сжимает"
        case .swipeVideos: "Свайп влево удаляет видео, вправо — оставляет, вниз — сжимает"
        case .compressPhotos: "Уменьшает размер фото, оставляя их на прежних местах в галерее"
        case .compressVideos: "Уменьшает размер видео"
        case .similarPhotos: "Находит похожие фото и дубликаты"
        }
    }

    var swatch: DS.Swatch {
        switch self {
        case .swipePhotos: .ocean
        case .swipeVideos: .sunset
        case .compressPhotos: .sky
        case .compressVideos: .grape
        case .similarPhotos: .lagoon
        }
    }

    /// Whether the mode is already implemented.
    var isAvailable: Bool {
        self != .similarPhotos
    }
}
