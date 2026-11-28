//
//  CardioPlanForm.swift
//  PowerJack
//
//  Picks what a cardio step runs in Wind Run: a run by time, by distance, or one of Wind Run's workouts.
//

import SwiftUI

struct CardioPlanForm: View {
    @AppStorage(AppSettings.Key.weightUnit) private var weightUnit = WeightUnit.deviceDefault

    enum Kind: String, CaseIterable, Identifiable {
        case time = "Time"
        case distance = "Distance"
        case workout = "Workout"
        var id: Self { self }
    }

    let saveTitle: String
    let onSave: (CardioPlan) -> Void

    @State private var kind: Kind
    @State private var minutes: Int
    /// Half kilometers or half miles, so the wheel steps by 0.5.
    @State private var halfUnits: Int
    @State private var workoutID: UUID?
    private let workouts = PowerJackRunBridge.windRunWorkouts()

    private static let minuteChoices = Array(stride(from: 5, through: 120, by: 5))
    private static let halfUnitChoices = Array(1...84)

    init(plan: CardioPlan? = nil, saveTitle: String = "Add", onSave: @escaping (CardioPlan) -> Void) {
        self.saveTitle = saveTitle
        self.onSave = onSave
        let unit = WeightUnit.current
        _kind = State(initialValue: plan?.workoutID != nil ? .workout : plan?.meters != nil ? .distance : .time)
        _minutes = State(initialValue: plan?.minutes ?? 20)
        let perUnit = unit == .pounds ? 1_609.344 : 1_000
        _halfUnits = State(initialValue: plan?.meters.map { max(1, Int(($0 / perUnit * 2).rounded())) } ?? (unit == .pounds ? 4 : 10))
        _workoutID = State(initialValue: plan?.workoutID)
    }

    private var metersPerUnit: Double { weightUnit == .pounds ? 1_609.344 : 1_000 }

    private var plan: CardioPlan? {
        switch kind {
        case .time: return .time(minutes: minutes)
        case .distance: return .distance(meters: Double(halfUnits) / 2 * metersPerUnit)
        case .workout: return workouts.first { $0.id == workoutID }.map(CardioPlan.workout)
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Run", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("A run in Wind Run between lifts. PowerJack opens it when you get to it and picks up its time and distance after.")
            }

            switch kind {
            case .time:
                Picker("Minutes", selection: $minutes) {
                    ForEach(Self.minuteChoices, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.wheel)
            case .distance:
                Picker("Distance", selection: $halfUnits) {
                    ForEach(Self.halfUnitChoices, id: \.self) {
                        Text(CardioPlan.distanceText(Double($0) / 2 * metersPerUnit, unit: weightUnit)).tag($0)
                    }
                }
                .pickerStyle(.wheel)
            case .workout:
                Section {
                    if workouts.isEmpty {
                        Text("Your Wind Run workouts show here once Wind Run has opened.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(workouts) { workout in
                        Button {
                            workoutID = workout.id
                        } label: {
                            HStack {
                                Text(workout.name).foregroundStyle(.primary)
                                Spacer()
                                if workout.id == workoutID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .accessibilityAddTraits(workout.id == workoutID ? .isSelected : [])
                    }
                }
            }
        }
        .navigationTitle("Cardio")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saveTitle) {
                    if let plan { onSave(plan) }
                }
                .disabled(plan == nil)
            }
        }
        .traceScreen("Cardio Step")
    }
}
