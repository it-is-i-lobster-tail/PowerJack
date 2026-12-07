import CoreGraphics
import SwiftUI
import Testing
@testable import PowerJack

@Suite("Spinning a pie")
struct PieSpinTests {
    private let center = CGPoint(x: 100, y: 100)

    @Test("Friction slows a flick and each seam absorbs extra speed without reversing it")
    func friction() {
        let free = PieTurn.remainingSpeed(-300, seconds: 0.1, hits: 0)
        let bumped = PieTurn.remainingSpeed(-300, seconds: 0.1, hits: 1)
        #expect(free > -300)
        #expect(bumped > free)
        #expect(bumped < 0)
    }

    @Test("Slow releases place exactly; reduced motion never coasts")
    func release() {
        #expect(PieTurn.releaseSpeed(25, reduceMotion: false) == 0)
        #expect(PieTurn.releaseSpeed(-300, reduceMotion: true) == 0)
        let gentle = PieTurn.releaseSpeed(-100, reduceMotion: false)
        #expect(gentle < 0 && gentle > -100)
        #expect(PieTurn.releaseSpeed(800, reduceMotion: false) > 800)
    }

    @Test("Turns run clockwise from twelve o'clock")
    func turns() {
        #expect(PieTurn.turn(of: CGPoint(x: 100, y: 0), from: center) == 0)
        #expect(abs(PieTurn.turn(of: CGPoint(x: 200, y: 100), from: center) - 0.25) < 1e-9)
        #expect(abs(PieTurn.turn(of: CGPoint(x: 100, y: 200), from: center) - 0.5) < 1e-9)
        #expect(abs(PieTurn.turn(of: CGPoint(x: 0, y: 100), from: center) - 0.75) < 1e-9)
    }

    @Test("Passing twelve o'clock is a small step, not a whole circle")
    func stepWraps() {
        #expect(abs(PieTurn.step(from: 0.95, to: 0.05) - 0.1) < 1e-9)
        #expect(abs(PieTurn.step(from: 0.05, to: 0.95) + 0.1) < 1e-9)
        #expect(abs(PieTurn.step(from: 0.2, to: 0.3) - 0.1) < 1e-9)
    }

    @Test("A turned pie picks the slice that has moved under the finger")
    func sliceUnderTurnedPie() {
        let pie = StudyPie(title: "Reps", slices: [
            .init(name: "Legs", value: 50, text: "50", color: 5), .init(name: "Back", value: 50, text: "50", color: 3),
        ])
        #expect(pie.slice(atTurn: 0.25, rotatedBy: .zero)?.name == "Legs")
        #expect(pie.slice(atTurn: 0.25, rotatedBy: .degrees(180))?.name == "Back")
        #expect(pie.slice(atTurn: 0.25, rotatedBy: .degrees(-180))?.name == "Back")
        #expect(pie.slice(atTurn: 0.25, rotatedBy: .degrees(720))?.name == "Legs")
    }

    @Test("At an exact seam, feedback follows the slice owning twelve in either direction")
    func bumperCrossings() {
        let seams = [0.0, 0.25, 0.875]
        #expect(PieTurn.crossings(from: 0, to: 0.125, seams: seams) == 1)
        #expect(PieTurn.crossings(from: 0.125, to: 0.14, seams: seams) == 1)
        #expect(PieTurn.crossings(from: 0.14, to: 0.125, seams: seams) == 1)
        #expect(PieTurn.crossings(from: 0.125, to: 0, seams: seams) == 1)
        #expect(PieTurn.crossings(from: -1, to: 1, seams: seams) == 6)
        #expect(PieTurn.crossings(from: 1, to: -1, seams: seams) == 6)
    }

    @Test("A small wedge reaches full focus and eases on either side of twelve")
    func focus() {
        let weight = { (turn: Double) in PieTurn.focus(at: turn, start: 0, width: 0.01) }
        #expect(weight(0.005) == 1)
        #expect(abs(weight(0) - 0.5) < 1e-9)
        #expect(weight(0.998) > 0 && weight(0.998) < weight(0))
        #expect(abs(weight(0.998) - weight(0.012)) < 1e-9)
        #expect(weight(0.1) == 0)
    }

    @Test("Coalesced samples count tiny wedges across wrap and on reversal")
    func denseCrossings() {
        let seams = [0.0, 0.001, 0.002, 0.5]
        #expect(PieTurn.crossings(from: -0.003, to: 0.01, seams: seams) == 3)
        #expect(PieTurn.crossings(from: 0.01, to: -0.003, seams: seams) == 3)
    }

    @Test("Only motion round the ring spins it, clockwise positive")
    func spinSpeed() {
        let top = CGPoint(x: 100, y: 0)
        // At twelve o'clock, moving right is clockwise: 100 pt/s at 100 pt out is 1 radian a second.
        #expect(abs(PieTurn.spinSpeed(of: CGSize(width: 100, height: 0), at: top, from: center) - 180 / .pi) < 1e-9)
        #expect(PieTurn.spinSpeed(of: CGSize(width: -100, height: 0), at: top, from: center) < 0)
        #expect(abs(PieTurn.spinSpeed(of: CGSize(width: 0, height: 100), at: top, from: center)) < 1e-9)
    }
}
