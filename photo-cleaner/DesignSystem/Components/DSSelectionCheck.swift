import SwiftUI

/// Round selection mark for media grids. The checkmark draws itself in
/// when selected and the badge pops with a little spring.
struct DSSelectionCheck: View {
    let isOn: Bool
    var swatch: DS.Swatch = .ocean
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Circle()
                .fill(.black.opacity(0.18))
                .background(.ultraThinMaterial, in: Circle())
                .opacity(isOn ? 0 : 1)

            Circle()
                .fill(swatch.gradient)
                .shadow(color: swatch.glow.opacity(0.5), radius: 6, y: 2)
                .scaleEffect(isOn ? 1 : 0.3)
                .opacity(isOn ? 1 : 0)

            Circle()
                .strokeBorder(.white, lineWidth: max(1.5, size * 0.08))

            DSCheckmarkShape()
                .trim(from: 0, to: isOn ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        .scaleEffect(isOn ? 1.06 : 1)
        .animation(.spring(response: 0.32, dampingFraction: 0.58), value: isOn)
        .accessibilityHidden(true)
    }
}

/// Short-long checkmark, drawn left to right so `trim` animates it like a pen stroke.
struct DSCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.67))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.73, y: rect.minY + rect.height * 0.36))
        return path
    }
}

#Preview {
    @Previewable @State var isOn = false
    DSSelectionCheck(isOn: isOn, swatch: .grape, size: 44)
        .padding(40)
        .background(DS.Swatch.sunset.gradient)
        .onTapGesture { isOn.toggle() }
}
