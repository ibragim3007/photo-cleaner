import SwiftUI

/// Section title with optional supporting line.
struct DSSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(title)
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Small uppercase capsule label ("Скоро", "Новое").
struct DSTag: View {
    let text: String
    var tint: Color = DS.Palette.textSecondary

    var body: some View {
        Text(text)
            .dsFont(DS.Typography.overline)
            .foregroundStyle(tint)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, DS.Spacing.xxs)
            .background(Capsule().fill(DS.Palette.surfaceMuted))
    }
}

/// Centered icon + title + message (+ optional action).
struct DSEmptyState<Actions: View>: View {
    let systemName: String
    var tint: Color = DS.Palette.textPrimary
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            DSIconBadge(systemName: systemName, tint: tint, size: .large)

            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(message)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)

            actions()
                .padding(.top, DS.Spacing.xs)
        }
        .padding(.horizontal, DS.Spacing.xxl)
        .frame(maxWidth: .infinity)
    }
}

extension DSEmptyState where Actions == EmptyView {
    init(systemName: String, tint: Color = DS.Palette.textPrimary, title: String, message: String) {
        self.init(systemName: systemName, tint: tint, title: title, message: message) { EmptyView() }
    }
}
