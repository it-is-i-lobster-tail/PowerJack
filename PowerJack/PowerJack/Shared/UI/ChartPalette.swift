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

    // Shades for a change, from the smallest to the biggest. A bigger change stands out more
    // from the background: deeper on light, brighter on dark.
    private static let gainShades = (light: (small: 0xA6DDC2, big: 0x0B5235), dark: (small: 0x2C6A50, big: 0x7EEBB8))
    private static let dropShades = (light: (small: 0xF3BBB1, big: 0x84291C), dark: (small: 0x7A3A30, big: 0xFFA898))

    /// A change up or down, shaded by its size next to the biggest change shown:
    /// light green for a small gain up to deep green for a big one, and the same in red for drops.
    static func change(_ value: Double, largest: Double, scheme: ColorScheme) -> Color {
        let shades = value < 0 ? dropShades : gainShades
        let range = scheme == .dark ? shades.dark : shades.light
        let size = largest > 0 ? min(abs(value) / largest, 1) : 1
        return mix(range.small, into: range.big, size)
    }

    static func color(at index: Int, scheme: ColorScheme) -> Color {
        let ink = inks[index % inks.count]
        let rgb = scheme == .dark ? ink.dark : ink.light
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    /// The color a fraction of the way from one hex color to another.
    private static func mix(_ from: Int, into to: Int, _ fraction: Double) -> Color {
        func channel(_ shift: Int) -> Double {
            let start = Double((from >> shift) & 255), end = Double((to >> shift) & 255)
            return (start + (end - start) * fraction) / 255
        }
        return Color(red: channel(16), green: channel(8), blue: channel(0))
    }
}
