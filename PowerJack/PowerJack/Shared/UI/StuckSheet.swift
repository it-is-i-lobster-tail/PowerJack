//
//  StuckSheet.swift
//  PowerJack
//
//  watchOS can drop a sheet that's asked for while a system alert or notification covers the app.
//  The sheet then stays set with nothing on screen, and every path that would show the next one
//  waits for it to close, so the workout's questions never come back. This decides what to do
//  when the watch checks: on wake, and a moment after asking for a sheet.
//

enum StuckSheet {
    enum Action: Equatable {
        /// Nothing is wrong, or the menu is up and owns the screen.
        case none
        /// No sheet is asked for: show one if the exercise on screen is waiting on it.
        case presentIfNeeded
        /// A sheet was asked for but never appeared: clear it and ask again.
        case recover
    }

    static func check<Sheet: Equatable>(requested: Sheet?, shown: Sheet?, menuIsUp: Bool) -> Action {
        guard !menuIsUp else { return .none }
        guard requested != nil else { return .presentIfNeeded }
        return shown == nil ? .recover : .none
    }
}
