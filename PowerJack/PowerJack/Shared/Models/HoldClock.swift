//
//  HoldClock.swift
//  PowerJack
//
//  A timed set's hold, read from the moment play was tapped: a 3 second Get Set, "GO", then the hold
//  counting down to the set's time. Both devices count from the same start, so they never drift apart.
//  Compiled into the watch app too.
//

import Foundation

nonisolated struct HoldClock: Equatable {
    enum Phase: Hashable {
        /// 3, 2, 1 before the hold.
        case getSet(Int)
        /// The first half second of the hold.
        case go
        case holding
        /// The full time was held.
        case done
    }

    static let getSetSeconds: TimeInterval = 3
    static let goSeconds: TimeInterval = 0.5
    /// The hold taps the wrist this long before its end.
    static let warningSeconds: TimeInterval = 10

    /// When play was tapped.
    let startedAt: Date
    /// The set's target, 5 seconds a rep.
    let reps: Int

    var holdStartsAt: Date { startedAt.addingTimeInterval(Self.getSetSeconds) }
    var duration: TimeInterval { TimeInterval(HoldTime.seconds(reps: reps)) }
    var endsAt: Date { holdStartsAt.addingTimeInterval(duration) }

    func phase(at date: Date) -> Phase {
        let elapsed = date.timeIntervalSince(startedAt)
        if elapsed < Self.getSetSeconds { return .getSet(max(1, Int((Self.getSetSeconds - elapsed).rounded(.up)))) }
        if date >= endsAt { return .done }
        return elapsed < Self.getSetSeconds + Self.goSeconds ? .go : .holding
    }

    /// Seconds still to hold, the whole hold during Get Set.
    func remaining(at date: Date) -> TimeInterval {
        min(duration, max(0, endsAt.timeIntervalSince(date)))
    }

    /// 0 as the hold starts, 1 at its end.
    func fractionHeld(at date: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(holdStartsAt) / duration))
    }

    /// What a stop at `date` logs: the time held, rounded down to 5 seconds, never past the target.
    func repsHeld(at date: Date) -> Int {
        min(reps, HoldTime.reps(held: date.timeIntervalSince(holdStartsAt)))
    }

    /// When each cue is felt: 3, 2 and 1, GO, 10 seconds left (on holds long enough for it) and the end.
    var cues: [(cue: HoldCue, date: Date)] {
        var cues: [(HoldCue, Date)] = (0..<Int(Self.getSetSeconds)).map { (.count, startedAt.addingTimeInterval(TimeInterval($0))) }
        cues.append((.go, holdStartsAt))
        if duration > Self.warningSeconds * 2 {
            cues.append((.warning, endsAt.addingTimeInterval(-Self.warningSeconds)))
        }
        cues.append((.done, endsAt))
        return cues
    }
}

nonisolated enum HoldCue: Equatable {
    case count, go, warning, done
}
