import SwiftUI

/// "Сжать фото", steps 2–4 on one screen: setup → progress → result.
/// Back stays open mid-run: the run carries on behind the app-wide snackbar.
struct PhotoCompressFlowScreen: View {
    @Bindable var viewModel: PhotoCompressViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            switch viewModel.phase {
            case .setup:
                PhotoCompressSetupView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .running, .replacing:
                PhotoCompressProgressView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            case .finished:
                PhotoCompressResultView(viewModel: viewModel, onDone: close)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(DS.Motion.standard, value: viewModel.phase == .finished)
        .animation(DS.Motion.standard, value: viewModel.phase == .setup)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dsScreenBackground()
        .navigationTitle(viewModel.phase == .setup ? setupTitle : "")
        .navigationBarTitleDisplayMode(.inline)
        // Leaving mid-run is fine — the run carries on behind the snackbar.
        // The result waits for «Готово».
        .navigationBarBackButtonHidden(viewModel.phase == .finished)
        .disablesSwipeBack(viewModel.phase == .finished)
        .showsBackgroundJob(viewModel)
        // Other jobs still show; this one is on screen.
        .backgroundJobBar()
        .dsToast($viewModel.toast)
    }

    /// Dropping Live has nothing to set up.
    private var setupTitle: String {
        viewModel.goal == .removeLive ? AppMode.livePhotos.title : String(localized: "Settings")
    }

    private func close() {
        viewModel.finish()
        dismiss()
    }
}
