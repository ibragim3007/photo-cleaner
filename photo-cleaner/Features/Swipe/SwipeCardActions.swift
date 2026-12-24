import SwiftUI
import Photos
import UIKit

/// «Поделиться» row of the «…» menu, for a photo or a video. Goes through the same sharer
/// as the swipe; the card stays on top whatever the sheet answers.
struct SwipeCardActions: View {
    let asset: PHAsset
    let sharer: SwipeSharer

    var body: some View {
        Button {
            Task { await sharer.share(asset) }
        } label: {
            DSMenuLabel(title: String(localized: "Share"), glyph: .share)
        }
    }
}

/// «Настроить свайпы» row of the «…» menu: opens the same screen as «Свайпы» in Settings.
/// The deck reads the layout live, so it's already in place on the way back.
struct SwipeCustomizeRow: View {
    let open: () -> Void

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            open()
        } label: {
            DSMenuLabel(title: String(localized: "Customize Swipes"), glyph: .gear, swatch: .grape)
        }
    }
}

/// Fixed footprint so even a long queue never moves the decision buttons.
/// Opens everything the swipes marked: the red badge counts deletions, a small violet
/// one at the foot counts photos waiting to be compressed.
struct SwipeTrashButton: View {
    let count: Int
    let size: String
    var compressCount = 0
    let open: () -> Void

    private var isEmpty: Bool { count == 0 && compressCount == 0 }

    var body: some View {
        Button(action: open) {
            Image(systemName: "trash")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .symbolEffect(.bounce, value: count + compressCount)
                .frame(width: 44, height: 44)
                .background(Circle().fill(DS.Palette.surface))
                .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : String(count))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textOnColor)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(DS.Palette.Tint.delete))
                            .offset(x: 3, y: -9)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if compressCount > 0 {
                        HStack(spacing: 2) {
                            DSGlyphView(glyph: .squeeze, size: 10, weight: 0.16, color: DS.Swatch.grape.onFill)
                            Text(compressCount > 99 ? "99+" : String(compressCount))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(DS.Swatch.grape.onFill)
                        }
                        .padding(.horizontal, 4)
                        .frame(minHeight: 18)
                        .background(Capsule().fill(DS.Swatch.grape.fill))
                        // A ring in the screen's color lifts the chip off the circle.
                        .overlay(Capsule().strokeBorder(DS.Palette.background, lineWidth: 1.5))
                        .offset(x: 5, y: 7)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(DS.Motion.press, value: compressCount > 0)
                .contentShape(Circle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .disabled(isEmpty)
        .opacity(isEmpty ? DS.Opacity.disabled : 1)
        .accessibilityLabel("Marked photos")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if count > 0 { parts.append(String(localized: "\(count) photos to delete, \(size)")) }
        if compressCount > 0 { parts.append(String(localized: "\(compressCount) to compress")) }
        return parts.isEmpty ? String(localized: "Empty") : parts.joined(separator: "; ")
    }
}
