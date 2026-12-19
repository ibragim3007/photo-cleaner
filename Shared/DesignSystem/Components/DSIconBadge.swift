import SwiftUI

/// SF Symbol on a soft tinted rounded square. Pass a swatch's `ink` as the tint.
struct DSIconBadge: View {
    enum Size {
        case regular, large

        var side: CGFloat {
            switch self {
            case .regular: DS.Size.iconBadge
            case .large: DS.Size.iconBadgeLarge
            }
        }

        var symbolSize: CGFloat {
            switch self {
            case .regular: 19
            case .large: 30
            }
        }

        var radius: CGFloat {
            switch self {
            case .regular: DS.Radius.m
            case .large: DS.Radius.l
            }
        }
    }

    let systemName: String
    var tint: Color = DS.Palette.textPrimary
    var size: Size = .regular

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size.symbolSize, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint)
            .frame(width: size.side, height: size.side)
            .background {
                RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                    .fill(tint.opacity(0.12))
            }
            .accessibilityHidden(true)
    }
}
