import SwiftUI

/// Photo Cleaner Design System.
///
/// Single source of truth for every visual decision in the app.
/// Never hardcode colors, fonts, paddings or radii in feature code —
/// use the tokens below instead:
///
/// - `DS.Palette`    — semantic colors (light / dark aware)
/// - `DS.Typography` — text styles, applied via `.dsFont(_:)`
/// - `DS.Spacing`    — 4pt spacing grid
/// - `DS.Radius`     — corner radii (always `.continuous`)
/// - `DS.Size`       — fixed component sizes
/// - `DS.Motion`     — animation curves
///
/// Components live in `DesignSystem/Components` and are prefixed with `DS`.
/// A live catalog of everything is available in the `DSCatalog` preview.
enum DS {}
