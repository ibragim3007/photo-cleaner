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
    var swatch: DS.Swatch = .ocean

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
                    // Slightly dimmed while the new settings are being encoded.
                    .opacity(isRendering && compressed != nil ? 0.8 : 1)
                    .animation(.easeOut(duration: 0.2), value: isRendering)

                layer(original, size: size)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: x)
                    }

                divider
                    .position(x: x, y: size.height / 2)
            }
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                label(title: "Before", value: DS.Format.bytes(originalBytes), isLoading: false)
                    .padding(DS.Spacing.s)
                    .opacity(split > 0.18 ? 1 : 0)
            }
            .overlay(alignment: .topTrailing) {
                label(
                    title: "After",
                    value: compressedBytes.map {
                        PhotoEncoder.isWorthReplacing(original: originalBytes, with: $0) ? DS.Format.bytes($0) : String(localized: "not smaller")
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
        .overlay(shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .overlay {
            if original == nil { ProgressView() }
        }
        .sensoryFeedback(.selection, trigger: zoom)
        .sensoryFeedback(.impact(weight: .light), trigger: isDragging) { _, new in new }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Before and after comparison")
        .accessibilityValue("Before \(DS.Format.bytes(originalBytes)), after \(compressedBytes.map(DS.Format.bytes) ?? String(localized: "calculating"))")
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
            // A thin scrim edge keeps the white line visible on bright photos.
            Rectangle()
                .fill(DS.Palette.scrim)
                .frame(width: 4.5)
            Rectangle()
                .fill(DS.Palette.textOnColor)
                .frame(width: 2.5)

            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(swatch.onFill)
            .frame(width: 44, height: 44)
            .background(Circle().fill(swatch.fill))
            .overlay(Circle().strokeBorder(DS.Palette.textOnColor, lineWidth: 2.5))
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

    private func label(title: LocalizedStringKey, value: String, isLoading: Bool, isAccent: Bool = false) -> some View {
        HStack(spacing: DS.Spacing.xxs) {
            Text(title)
                .opacity(0.8)
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(isAccent ? swatch.onFill : DS.Palette.textOnColor)
            } else {
                Text(value)
                    .fontWeight(.bold)
                    .contentTransition(.numericText())
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(isAccent ? swatch.onFill : DS.Palette.textOnColor)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background(Capsule().fill(isAccent ? swatch.fill : DS.Palette.scrim))
        .animation(.snappy, value: isLoading)
    }
}
