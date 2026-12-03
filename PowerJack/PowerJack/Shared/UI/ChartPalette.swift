import SwiftUI

/// Every chart's colors, in one place. Charts that color by state, such as volume tiers, keep their own.
enum ChartPalette {
    // Alternate cool and warm inks, with a brighter partner for dark backgrounds.
    private static let inks: [(light: Int, dark: Int)] = [
        (0x126C49, 0x5CD49F), (0xA24F0F, 0xFFAE66), (0x286A85, 0x78C7E7), (0x8E486A, 0xEDA2C7),
        (0x586B14, 0xBAD671), (0x665292, 0xBDACF2), (0x087473, 0x65D4CA), (0xA04032, 0xFF9685),
        (0x426095, 0x9EBAFF), (0x866316, 0xEDCB72), (0x43764B, 0x96D498), (0x864780, 0xE3A4DA)
    ]

    /// The ink for a chart with a single series.
    static func primary(_ scheme: ColorScheme) -> Color { color(at: 0, scheme: scheme) }

    /// A change up or down: a gain takes the primary green, a drop the palette's red.
    static func change(_ value: Double, scheme: ColorScheme) -> Color {
        color(at: value < 0 ? 7 : 0, scheme: scheme)
    }

    static func color(at index: Int, scheme: ColorScheme) -> Color {
        let ink = inks[index % inks.count]
        let rgb = scheme == .dark ? ink.dark : ink.light
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}
