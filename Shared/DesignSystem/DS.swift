import SwiftUI

/// CleanMe Design System.
///
/// Every token — colors, type, spacing, radii, sizes, motion — lives in one file:
/// `DSTheme.swift`. Never hardcode colors, fonts, paddings or radii in feature code.
///
/// - `DS.Palette`    — semantic colors (light / dark aware)
/// - `DS.Swatch`     — flat feature colors: `fill`, `ink`, `soft`, `onFill`
/// - `DS.Typography` — text styles, applied via `.dsFont(_:)`
/// - `DS.Spacing`    — 4pt spacing grid
/// - `DS.Radius`     — corner radii (always `.continuous`)
/// - `DS.Size`, `DS.Line`, `DS.Opacity`, `DS.Motion`
///
/// The style is flat, after the app icon: no gradients, glows, shadows, blur or sheens.
/// One exception: `dsShimmer`, kept for Home's recommendation card and «Начните здесь» tile.
/// Components live in `DesignSystem/Components` and are prefixed with `DS`.
enum DS {}
