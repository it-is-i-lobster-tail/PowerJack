import SwiftUI

struct WorkoutWeekCard: View {
    let workouts: DataSummary.Workouts
    @Environment(\.colorScheme) private var scheme

    private var days: [Date] { workouts.days(in: workouts.currentWeek) }

    private var suffix: String {
        let noun = workouts.done == 1 ? "workout" : "workouts"
        if let goal = workouts.goal { return "\(noun) · Goal \(goal)" }
        if let usual = workouts.usual { return "\(noun) · Usually \(usual)" }
        return noun
    }

    private var spokenDays: String {
        days.map { day in
            let count = workouts.byDay[day]?.count ?? 0
            return "\(day.formatted(workouts.dateStyle.weekday(.wide))), \(count)"
        }.joined(separator: ". ")
    }

    var body: some View {
        NavigationLink(value: DataRoute.workoutWeek) {
            DataCard(caption: "This week") {
                BigNumber(value: String(workouts.done), unit: suffix)
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        dayMarker(day, count: workouts.byDay[day]?.count ?? 0,
                                  today: workouts.calendar.isDate(day, inSameDayAs: workouts.today),
                                  ink: ChartPalette.primary(scheme))
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("This week, \(workouts.done) \(suffix)")
        .accessibilityValue(Text(verbatim: spokenDays))
        .accessibilityHint("Opens workout history.")
        .accessibilityIdentifier("data.home.week")
    }

    private func dayMarker(_ day: Date, count: Int, today: Bool, ink: Color) -> some View {
        VStack(spacing: 5) {
            Text(day, format: workouts.dateStyle.weekday(.abbreviated))
                .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.65)
            ZStack {
                Circle().fill(count > 0 ? ink : Color.secondary.opacity(0.12))
                if count == 1 {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.background)
                } else if count > 1 {
                    Text("\(count)").font(.caption.bold()).foregroundStyle(.background)
                }
            }
            .frame(width: 26, height: 26)
            .padding(3)
            .overlay { if today { Circle().strokeBorder(ink, lineWidth: 1.5) } }
        }
        .frame(maxWidth: .infinity)
    }
}

struct WorkoutWeekPage: View {
    let workouts: DataSummary.Workouts
    let unit: WeightUnit
    @State private var selected: Date

    init(workouts: DataSummary.Workouts, unit: WeightUnit) {
        self.workouts = workouts
        self.unit = unit
        _selected = State(initialValue: workouts.calendar.startOfDay(for: workouts.today))
    }

    private var calendar: Calendar { workouts.calendar }
    private var month: Date { calendar.dateInterval(of: .month, for: selected)?.start ?? selected }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: month) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: month)
        }
    }

    var body: some View {
        List {
            VStack(spacing: 8) {
                HStack {
                    Text(month, format: workouts.dateStyle.month(.wide).year()).font(.headline)
                    Spacer()
                    monthButton(-1)
                    monthButton(1)
                }
                let dates = days
                let blanks = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
                Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                    GridRow {
                        ForEach(workouts.days(in: workouts.currentWeek), id: \.self) { day in
                            Text(day, format: workouts.dateStyle.weekday(.narrow))
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    ForEach(0..<((blanks + dates.count + 6) / 7), id: \.self) { row in
                        GridRow {
                            ForEach(0..<7, id: \.self) { column in
                                let index = row * 7 + column - blanks
                                if dates.indices.contains(index) {
                                    dayButton(dates[index])
                                } else {
                                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                                }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)

            Section(selected.formatted(workouts.dateStyle.weekday(.wide).month(.wide).day())) {
                let logs = workouts.byDay[selected, default: []]
                if logs.isEmpty {
                    Text("No workouts logged.").foregroundStyle(.secondary)
                }
                ForEach(logs) { log in
                    NavigationLink {
                        WorkoutSessionLog(log: log, unit: unit)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(log.name)
                            Text(log.exercises.map(\.name).joined(separator: " · "))
                                .lineLimit(2).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Workout history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func monthButton(_ step: Int) -> some View {
        let target = calendar.date(byAdding: .month, value: step, to: month) ?? month
        return Button {
            selected = target
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(step < 0 ? "Previous month" : "Next month")
        .disabled(calendar.compare(target, to: workouts.firstDay, toGranularity: .month) == .orderedAscending
                  || target > workouts.today)
    }

    private func dayButton(_ day: Date) -> some View {
        let count = workouts.byDay[day, default: []].count
        let isSelected = day == selected
        let isToday = calendar.isDate(day, inSameDayAs: workouts.today)
        return Button {
            selected = day
        } label: {
            VStack(spacing: 1) {
                Text(day, format: workouts.dateStyle.day())
                    .font(.body.weight(isSelected || isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : .primary)
                    .padding(4)
                    .frame(minWidth: 29, minHeight: 29)
                    .background { if isSelected { Circle().fill(.blue) } }
                    .overlay { if isToday && !isSelected { Circle().strokeBorder(.blue) } }
                Group {
                    if count == 1 { Image(systemName: "checkmark") }
                    else if count > 1 { Text("\(count)") }
                    else { Color.clear }
                }
                .font(.caption2.bold()).foregroundStyle(.green).frame(height: 13)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(day > workouts.today)
        .accessibilityLabel(day.formatted(workouts.dateStyle.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue("\(isToday ? "Today, " : "")\(count) \(count == 1 ? "workout" : "workouts")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct WorkoutSessionLog: View {
    let log: DataSummary.LoggedWorkout
    let unit: WeightUnit

    var body: some View {
        List {
            ForEach(Array(log.exercises.enumerated()), id: \.offset) { _, exercise in
                Section(exercise.name) {
                    rows(exercise.warmups, for: exercise, label: "Warm-up")
                    rows(exercise.sets, for: exercise, label: "Set")
                }
            }
        }
        .navigationTitle(log.name)
        .navigationSubtitle(log.date.formatted(.dateTime.weekday().month().day().year()))
    }

    private func rows(_ sets: [StudySet], for exercise: StudySession, label: String) -> some View {
        ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
            if set.status == .complete {
                let load = set.load.flatMap { weight in
                    exercise.repsOnly || exercise.usesBands ? nil : "\(DataFormat.load(weight, unit)) \(unit.symbol)"
                }
                let reps = set.reps.map { HoldTime.countText($0, timed: exercise.timed) }
                let values = [load, reps].compactMap { $0 }
                LabeledContent("\(label) \(index + 1)", value: values.isEmpty ? "Logged" : values.joined(separator: " × "))
            }
        }
    }
}
