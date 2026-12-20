import SwiftUI

/// "Сжать видео", steps 2–4 on one screen: setup → progress → result.
/// Back stays open mid-run: the run carries on behind the app-wide snackbar.
struct CompressFlowScreen: View {
    @Bindable var viewModel: VideoCompressViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            switch viewModel.phase {
            case .setup:
                CompressSetupView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .running:
                CompressProgressView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            case .finished:
                CompressResultView(viewModel: viewModel, onDone: close)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(DS.Motion.standard, value: viewModel.phase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dsScreenBackground()
        .navigationTitle(viewModel.phase == .setup ? String(localized: "Settings") : "")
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

    private func close() {
        viewModel.finish()
        dismiss()
    }
}
