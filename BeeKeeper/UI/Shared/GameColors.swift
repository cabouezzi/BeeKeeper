import SwiftUI

/// Shared colors for game controls and information panels.
enum GameColors {
    private static let ink = Color(red: 0.14, green: 0.08, blue: 0.04)
    private static let maple = Color(red: 1, green: 0.77, blue: 0.43)
    private static let amber = Color(red: 1, green: 0.66, blue: 0.12)

    static let foreground = ink
    static let secondaryForeground = ink.opacity(0.75)
    static let foregroundOnDark = Color.white
    static let disabledForeground = ink.opacity(0.65)
    static let background = maple
    static let hudBackgroundOpacity: Double = 0.8
    static let panel = maple.opacity(0.8)
    static let normalSurface = maple.opacity(0.8)
    static let focusedSurface = amber
    static let outline = ink
    static let insetOutline = ink.opacity(0.85)
    static let separator = ink.opacity(0.12)
    static let highlight = Color.white
    static let backdrop = Color.black.opacity(0.35)
    static let panelShadow = ink.opacity(0.3)
    static let progressTrack = ink.opacity(0.12)

    static let primaryButton = amber
    static let primaryButtonTop = Color(red: 1, green: 0.8, blue: 0.22)
    static let primaryButtonBottom = Color(red: 1, green: 0.5, blue: 0.02)
    static let primaryButtonShadow = Color(red: 0.62, green: 0.27, blue: 0.02)
    static let disabledSurface = Color(red: 0.72, green: 0.52, blue: 0.3)
    static let disabledButtonTop = Color(red: 0.84, green: 0.69, blue: 0.45)
    static let disabledButtonShadow = Color(red: 0.5, green: 0.36, blue: 0.23)

    static let honey = amber
    static let pollen = Color(uiColor: .systemYellow)
    static let beeBread = Color(uiColor: .baige)
    static let progress = amber
}
