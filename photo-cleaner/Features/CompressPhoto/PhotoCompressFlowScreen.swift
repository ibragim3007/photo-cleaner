import SwiftUI

/// "Сжать фото", steps 2–4 on one screen: setup → progress → result.
/// Navigation back is locked while photos are being compressed or swapped.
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
