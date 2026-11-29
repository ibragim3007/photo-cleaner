import SwiftUI

/// Before / after of one real photo: drag the divider to compare, double-tap to zoom in
/// on details. Both halves are the same picture — the right one is truly re-encoded
/// with the current settings, and the size under it is the real result.
struct PhotoCompareCard: View {
    let original: UIImage?
    let compressed: UIImage?
    let originalBytes: Int64
    let compressedBytes: Int64?
    let isRendering: Bool
    var swatch: DS.Swatch = .sky

    @State private var split: CGFloat = 0.5
    @State private var zoom: CGFloat = 1
    @State private var anchor: UnitPoint = .center
    @State private var isDragging = false

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let x = size.width * split

            ZStack(alignment: .leading) {
                layer(compressed ?? original, size: size)
                    .overlay {
                        // Soft shimmer while the new settings are being encoded.
                        if isRendering && compressed != nil {
                            Color.white.opacity(0.08).transition(.opacity)
                        }
                    }

                layer(original, size: size)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: x)
                    }

                divider
                    .position(x: x, y: size.height / 2)
            }
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                label(title: "До", value: DS.Format.bytes(originalBytes), isLoading: false)
                    .padding(DS.Spacing.s)
                    .opacity(split > 0.18 ? 1 : 0)
            }
            .overlay(alignment: .topTrailing) {
                label(
                    title: "После",
                    value: compressedBytes.map {
                        PhotoEncoder.isWorthReplacing(original: originalBytes, with: $0) ? DS.Format.bytes($0) : "не легче"
                    } ?? "",
                    isLoading: compressedBytes == nil || isRendering,
                    isAccent: true
                )
                .padding(DS.Spacing.s)
                .opacity(split < 0.82 ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.15), value: split > 0.18)
            .animation(.easeOut(duration: 0.15), value: split < 0.82)
            .contentShape(shape)
            .gesture(dragGesture(width: size.width))
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { value in
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        if zoom > 1 {
                            zoom = 1
                        } else {
                            anchor = UnitPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                            zoom = 2.6
                        }
                    }
                }
            )
        }
        .background(DS.Palette.surfaceMuted)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.5), lineWidth: 1))
        .shadow(color: Color(hex: 0x14184A).opacity(0.22), radius: 18, y: 10)
        .overlay {
            if original == nil { ProgressView() }
        }
        .sensoryFeedback(.selection, trigger: zoom)
        .sensoryFeedback(.impact(weight: .light), trigger: isDragging) { _, new in new }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сравнение до и после")
        .accessibilityValue("До \(DS.Format.bytes(originalBytes)), после \(compressedBytes.map(DS.Format.bytes) ?? "считаем")")
    }

    private func layer(_ image: UIImage?, size: CGSize) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(zoom, anchor: anchor)
                    .clipped()
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: Divider

    private var divider: some View {
        ZStack {
            Rectangle()
                .fill(.white)
                .frame(width: 2.5)
                .shadow(color: .black.opacity(0.35), radius: 4)

            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(swatch.gradient))
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .shadow(color: swatch.glow.opacity(0.5), radius: 10, y: 4)
            .scaleEffect(isDragging ? 1.12 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDragging)
        }
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if !isDragging { isDragging = true }
                split = min(max(value.location.x / max(1, width), 0.04), 0.96)
            }
            .onEnded { _ in
                isDragging = false
            }
    }

    // MARK: Labels

    private func label(title: String, value: String, isLoading: Bool, isAccent: Bool = false) -> some View {
        HStack(spacing: DS.Spacing.xxs) {
            Text(title)
                .opacity(0.8)
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)
            } else {
                Text(value)
                    .fontWeight(.bold)
                    .contentTransition(.numericText())
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background {
            if isAccent {
                Capsule().fill(swatch.gradient.opacity(0.85))
            } else {
                Capsule().fill(.black.opacity(0.3))
            }
        }
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .animation(.snappy, value: isLoading)
    }
}
