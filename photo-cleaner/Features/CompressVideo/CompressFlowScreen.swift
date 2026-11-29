import SwiftUI

/// "Сжать видео", steps 2–4 on one screen: setup → progress → result.
/// Navigation back is locked while videos are being compressed.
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
        .navigationTitle(viewModel.phase == .setup ? "Настройка" : "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(viewModel.phase != .setup)
        .disablesSwipeBack(viewModel.phase != .setup)
        .dsToast($viewModel.toast)
    }

    private func close() {
        viewModel.finish()
        dismiss()
    }
}
