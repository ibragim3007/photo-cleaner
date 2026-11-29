import SwiftUI

/// Root navigation: home menu → selected mode.
struct AppRootView: View {
    @State private var path: [AppMode] = []

    var body: some View {
        NavigationStack(path: $path) {
            HomeView { mode in path.append(mode) }
                .navigationDestination(for: AppMode.self, destination: destination)
        }
        .tint(DS.Palette.accent)
        .sensoryFeedback(.selection, trigger: path.count)
    }

    @ViewBuilder
    private func destination(for mode: AppMode) -> some View {
        switch mode {
        case .swipePhotos:
            PhotoSwipeScreen()
        case .swipeVideos:
            VideoSwipeScreen()
        case .compressVideos:
            VideoCompressScreen()
        case .compressPhotos:
            PhotoCompressScreen()
        case .similarPhotos:
            ComingSoonView(mode: mode)
        }
    }
}

#Preview {
    AppRootView()
}
