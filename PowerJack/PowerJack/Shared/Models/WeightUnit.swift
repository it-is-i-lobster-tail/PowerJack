//
//  WeightUnit.swift
//  PowerJack
//
//  The unit weights are shown and typed in. Sets always store tenths of a pound,
//  so changing the unit converts what is shown and never changes what was logged.
//

import Foundation

enum WeightUnit: String, Codable, CaseIterable, Identifiable {
    case pounds = "lb"
    case kilograms = "kg"

    nonisolated static let kilogramsPerPound = 0.45359237

    var id: Self { self }

    var symbol: String { rawValue }

    var name: String {
        switch self {
        case .pounds: "Pounds"
        case .kilograms: "Kilograms"
        }
    }

    /// Takes the place of the Settings pick within one task. Settings are shared by every test running at once,
    /// so tests that need a unit pin it here instead.
    @TaskLocal static var pinned: WeightUnit?

    /// The unit picked in Settings. The iPhone saves one at first launch (see `saveDeviceDefaultIfUnpicked`),
    /// so the device's measurement system only fills in where nothing is saved yet, like a new watch.
    static var current: WeightUnit {
        pinned ?? saved(in: .standard) ?? deviceDefault
    }

    /// Saves the device's unit as the pick, once, at the iPhone app's first launch. After that only
    /// Settings changes it, so a later region or measurement system change never switches it.
    static func saveDeviceDefaultIfUnpicked(in defaults: UserDefaults = .standard) {
        guard saved(in: defaults) == nil else { return }
        defaults.set(deviceDefault.rawValue, forKey: AppSettings.Key.weightUnit)
    }

    private static func saved(in defaults: UserDefaults) -> WeightUnit? {
        defaults.string(forKey: AppSettings.Key.weightUnit).flatMap(WeightUnit.init(rawValue:))
    }

    static var deviceDefault: WeightUnit {
        Locale.current.measurementSystem == .us ? .pounds : .kilograms
    }

    /// One unit in kilograms.
    nonisolated var kilograms: Double {
        switch self {
        case .pounds: Self.kilogramsPerPound
        case .kilograms: 1
        }
    }

    /// The heaviest weight a set can log, in this unit.
    var maxEntry: Double {
        switch self {
        case .pounds: Double(WorkoutSet.maxWeightPounds)
        case .kilograms: (Double(WorkoutSet.maxWeightPounds) * Self.kilogramsPerPound).rounded(.down)
        }
    }

    func value(fromTenthsPounds tenths: Int) -> Double {
        Double(tenths) / 10 * Self.kilogramsPerPound / kilograms
    }

    /// `pounds` in tenths of a pound, the way sets store weight.
    nonisolated static func tenthsPounds(fromPounds pounds: Double) -> Int {
        Int((pounds * 10).rounded())
    }

    nonisolated func tenthsPounds(from value: Double) -> Int {
        Int((value * kilograms / Self.kilogramsPerPound * 10).rounded())
    }

    /// e.g. "102.5" in kilograms or "225" in pounds, without the unit.
    func format(tenthsPounds tenths: Int) -> String {
        value(fromTenthsPounds: tenths).formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }

    /// `text` with each weight written as "<number> lb" shown in this unit. Planner notes are saved
    /// as finished lines in pounds, older ones too, so a lifter in kilograms reads "+2.5 kg" for "+5.5 lb".
    func showingWeights(in text: String) -> String {
        guard self == .kilograms else { return text }
        return text.replacing(/(\d[\d.,]*) lb\b/) { match in
            guard let pounds = try? Double(String(match.1), format: .number) else { return String(match.0) }
            let kilograms = pounds * Self.kilogramsPerPound
            return "\(kilograms.formatted(.number.precision(.fractionLength(0...1)))) kg"
        }
    }

    /// Kilograms as a unit, for the two conversions below, which share their names with it.
    private static let kilogramsUnit: WeightUnit = .kilograms

    static func kilograms(fromTenthsPounds tenths: Int) -> Double {
        kilogramsUnit.value(fromTenthsPounds: tenths)
    }

    static func tenthsPounds(fromKilograms kilograms: Double) -> Int {
        kilogramsUnit.tenthsPounds(from: kilograms)
    }
}
