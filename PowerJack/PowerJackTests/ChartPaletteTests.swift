import SwiftUI
import Testing
@testable import PowerJack

@MainActor
struct ChartPaletteTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func changeShadesGrowWithSize(scheme: ColorScheme) {
        let smallGain = ChartPalette.change(1, largest: 10, scheme: scheme)
        let bigGain = ChartPalette.change(10, largest: 10, scheme: scheme)
        let bigDrop = ChartPalette.change(-10, largest: 10, scheme: scheme)
        #expect(smallGain != bigGain)
        #expect(bigGain != bigDrop)
        #expect(ChartPalette.change(-20, largest: 10, scheme: scheme) == bigDrop)
        #expect(ChartPalette.change(5, largest: 0, scheme: scheme) == bigGain)
    }
}
