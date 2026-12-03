import Charts
import SwiftUI

// The Workouts chart: time spent training, how workout length grows with its size, and where the time goes.

/// Finished workouts by day and length, read from the Data history.
struct TrainingCalendar {
    struct Session: Identifiable {
        let id: String
        let date: Date
        let minutes: Double?
        /// Exercises with at least one finished working set.
        var exercises = 0
        /// Finished working sets.
        var sets = 0
    }

    let sessions: [Session]
    let calendar: Calendar
    let today: Date

    init(history: StudyHistory) {
        calendar = history.calendar
        today = history.today
        let lifts = Dictionary(grouping: history.sessions.filter { !$0.done.isEmpty }, by: \.workout)
        sessions = history.workouts.compactMap { workout in
            guard workout.status == .complete, let date = workout.date, date <= history.today else { return nil }
            let own = lifts[workout.key] ?? []
            return Session(id: workout.key, date: date, minutes: workout.seconds.map { $0 / 60 },
                           exercises: Set(own.map(\.key)).count, sets: own.reduce(0) { $0 + $1.done.count })
        }
    }

    func weekStart(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
    private func week(_ date: Date, plus weeks: Int) -> Date {
        calendar.date(byAdding: .weekOfYear, value: weeks, to: date) ?? date
    }

    /// Each week's first day from `start` through this week.
    func weeks(from start: Date) -> [Date] {
        var result: [Date] = []
        var cursor = weekStart(start)
        let last = weekStart(today)
        while cursor <= last {
            result.append(cursor)
            cursor = week(cursor, plus: 1)
        }
        return result
    }

    /// The range's weeks, or every week since the first workout.
    func weeks(in range: ChartRange) -> [Date] {
        let start = range.interval(today: today, calendar: calendar)?.start ?? sessions.map(\.date).min() ?? today
        return weeks(from: start)
    }

    func sessions(in weeks: [Date]) -> [Session] {
        guard let first = weeks.first else { return [] }
        return sessions.filter { $0.date >= first && $0.date <= today }
    }

    /// Minutes trained in each week.
    func minutesByWeek(_ weeks: [Date]) -> [(week: Date, minutes: Double)] {
        let grouped = Dictionary(grouping: sessions(in: weeks)) { weekStart($0.date) }
        return weeks.map { ($0, (grouped[$0] ?? []).compactMap(\.minutes).reduce(0, +)) }
    }
}

extension StudyHistory {
    /// The longest gap one set can claim. Longer is a pause or a forgotten check-off, not training time.
    static let longestSetGap: TimeInterval = 15 * 60

    /// Where workout time went, by muscle group, muscle and exercise. Each set gets the time since the
    /// set logged before it (or the workout's start), so rest before a set counts toward that set's muscle.
    func timePie(from start: Date) -> StudyPie? {
        let shown = sessions.filter { $0.date >= start && $0.date <= today && $0.primary != nil }
        let seconds = setSeconds(shown)
        let pie = musclePie("Time spent", .time, parts: muscleParts, shown) { seconds[Self.timeID($0)] ?? 0 }
        return pie.total > 0 ? pie : nil
    }

    /// One exercise's place in one workout.
    static func timeID(_ session: StudySession) -> String { "\(session.workout)#\(session.slot)#\(session.key)" }

    /// Seconds each exercise's sets claimed, warm-ups included, keyed by `timeID`. Pass every exercise
    /// of a workout, so each set measures from the one logged before it.
    func setSeconds(_ shown: [StudySession]) -> [String: Int] {
        let began = Dictionary(workouts.compactMap { w in w.began.map { (w.key, $0) } }, uniquingKeysWith: { a, _ in a })
        var seconds: [String: Int] = [:]
        for (workout, lifts) in Dictionary(grouping: shown, by: \.workout) {
            let logged = lifts.flatMap { lift in
                (lift.warmups + lift.sets).filter { $0.status == .complete }.compactMap { set in set.logged.map { (Self.timeID(lift), $0) } }
            }.sorted { $0.1 < $1.1 }
            var previous = began[workout]
            for (lift, date) in logged {
                if let previous {
                    seconds[lift, default: 0] += Int(min(Self.longestSetGap, max(0, date.timeIntervalSince(previous))))
                }
                previous = date
            }
        }
        return seconds
    }

    /// `setSeconds` for one exercise, measured within the whole of each workout it was in.
    func setSeconds(forExercise key: String) -> [String: Int] {
        let workouts = Set(sessions.filter { $0.key == key }.map(\.workout))
        return setSeconds(sessions.filter { workouts.contains($0.workout) && $0.primary != nil })
    }
}

enum WorkoutTime {
    /// "2h 41m" or "53m".
    static func text(minutes: Double) -> String {
        Duration.seconds((minutes * 60).rounded()).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

// MARK: - Charts

struct TimeTileFigure: View {
    let calendar: TrainingCalendar
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let weeks = calendar.minutesByWeek(calendar.weeks(in: .threeMonths))
        Chart(weeks, id: \.week) { week in
            BarMark(x: .value("Week", week.week, unit: .weekOfYear), y: .value("Hours", week.minutes / 60))
                .foregroundStyle(ChartPalette.primary(scheme))
                .clipShape(.rect(cornerRadius: 3))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

struct TimeHeader: View {
    let calendar: TrainingCalendar
    let range: ChartRange
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let weeks = calendar.weeks(in: range)
        let total = calendar.minutesByWeek(weeks).map(\.minutes).reduce(0, +)
        let lengths = calendar.sessions(in: weeks).compactMap(\.minutes)
        VStack(alignment: .leading, spacing: 4) {
            Text("\(WorkoutTime.text(minutes: total / Double(max(1, weeks.count)))) a week")
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(ChartPalette.primary(scheme))
            if !lengths.isEmpty {
                Text("Workouts average \(WorkoutTime.text(minutes: lengths.reduce(0, +) / Double(lengths.count)))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

struct TimePageContent: View {
    let calendar: TrainingCalendar
    let history: StudyHistory
    let range: ChartRange
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let weeks = calendar.minutesByWeek(calendar.weeks(in: range))
        let average = weeks.map(\.minutes).reduce(0, +) / Double(max(1, weeks.count))
        let sessions = calendar.sessions(in: weeks.map(\.week)).filter { $0.minutes != nil }
        let typical = sessions.compactMap(\.minutes).reduce(0, +) / Double(max(1, sessions.count))
        let longest = sessions.compactMap(\.minutes).max() ?? 0
        let color = ChartPalette.primary(scheme)
        VStack(alignment: .leading, spacing: 16) {
            section("Time each week") {
                Chart {
                    ForEach(weeks, id: \.week) { week in
                        BarMark(x: .value("Week", week.week, unit: .weekOfYear), y: .value("Hours", week.minutes / 60))
                            .foregroundStyle(color)
                            .clipShape(.rect(cornerRadius: 3))
                    }
                    RuleMark(y: .value("Average", average / 60))
                        .foregroundStyle(Color.primary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel { if let hours = value.as(Double.self) { Text("\(hours.studyNumber)h") } }
                    }
                }
                .frame(height: 200)
            }
            section("Workout length") {
                Chart {
                    ForEach(sessions) { session in
                        PointMark(x: .value("Date", session.date, unit: .day), y: .value("Minutes", session.minutes ?? 0))
                            .foregroundStyle(color)
                            .symbolSize(28)
                    }
                    RuleMark(y: .value("Typical", typical))
                        .foregroundStyle(Color.primary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel { if let minutes = value.as(Double.self) { Text("\(Int(minutes))m") } }
                    }
                }
                .chartYScale(domain: max(0, ((sessions.compactMap(\.minutes).min() ?? 0) / 10).rounded(.down) * 10 - 10)...max(60, longest + 5))
                .frame(height: 150)
                HStack(spacing: 0) {
                    stat(WorkoutTime.text(minutes: typical), "average")
                    stat(WorkoutTime.text(minutes: longest), "longest")
                    stat("\(sessions.count)", "workouts")
                }
                .padding(.top, 4)
            }
            WorkoutSizeChart(sessions: sessions)
            if let pie = history.timePie(from: weeks.first?.week ?? calendar.today) {
                VStack(alignment: .leading, spacing: 10) {
                    StudyPiesView(pies: [pie], note: nil, compact: false)
                    Text("Each set counts the time since the set before it, rest included, toward the muscle its exercise works most. Tap a slice, then tap it again to see its muscles and exercises.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(14)
                .powerJackGroupedCard()
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(14)
        .powerJackGroupedCard()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Gallery tile

/// The Workouts tile: name, average workout length, time a week, then weekly time bars.
struct WorkoutTimeTile: View {
    let calendar: TrainingCalendar

    var body: some View {
        let weeks = calendar.weeks(in: .threeMonths)
        let minutes = calendar.minutesByWeek(weeks).map(\.minutes)
        let lengths = calendar.sessions(in: weeks).compactMap(\.minutes)
        VStack(alignment: .leading, spacing: 4) {
            Text(TrainingStudy.workouts.caption).font(.subheadline.weight(.semibold))
            Text("Workouts average " + WorkoutTime.text(minutes: lengths.reduce(0, +) / Double(max(1, lengths.count))))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text(WorkoutTime.text(minutes: minutes.reduce(0, +) / Double(max(1, minutes.count))) + " a week")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            TimeTileFigure(calendar: calendar)
                .aspectRatio(1.7, contentMode: .fit)
                .padding(.top, 4)
        }
        .foregroundStyle(.primary)
    }
}

/// Workout length against how much the workout held, one dot per workout, with a fitted line.
struct WorkoutSizeChart: View {
    let sessions: [TrainingCalendar.Session]
    enum Count: String, CaseIterable, Identifiable {
        case exercises = "Exercises", sets = "Sets"
        var id: Self { self }
    }
    @AppStorage("data.workoutTime.sizeCount") private var count = Count.exercises
    @Environment(\.colorScheme) private var scheme

    private func size(_ session: TrainingCalendar.Session) -> Double {
        Double(count == .exercises ? session.exercises : session.sets)
    }

    var body: some View {
        let points = sessions.compactMap { s in s.minutes.map { (x: size(s), y: $0, id: s.id) } }.filter { $0.x > 0 }
        let fit = Self.fit(points.map { ($0.x, $0.y) })
        let xs = points.map(\.x)
        let color = ChartPalette.primary(scheme)
        VStack(alignment: .leading, spacing: 10) {
            Text("Time vs \(count.rawValue.lowercased())").font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Count", selection: $count) {
                ForEach(Count.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Chart {
                ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                    // Whole-number counts stack up, so each dot shifts a little sideways to stay visible.
                    let spread = count == .exercises ? 0.3 : 0.6
                    PointMark(x: .value(count.rawValue, point.x + (Double(index * 37 % 11) / 10 - 0.5) * spread),
                              y: .value("Minutes", point.y))
                        .foregroundStyle(color.opacity(0.75))
                        .symbolSize(40)
                }
                if let fit, let low = xs.min(), let high = xs.max(), high > low {
                    ForEach([low, high], id: \.self) { x in
                        LineMark(x: .value(count.rawValue, x), y: .value("Minutes", fit.base + fit.slope * x), series: .value("Fit", "fit"))
                            .foregroundStyle(Color.primary.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }
            }
            .chartXScale(domain: max(0, (xs.min() ?? 0) - 1)...((xs.max() ?? 1) + 1))
            .chartXAxis {
                AxisMarks(values: .stride(by: count == .exercises ? 1 : 2)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let n = value.as(Double.self) { Text("\(Int(n))") } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel { if let minutes = value.as(Double.self) { Text("\(Int(minutes))m") } }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 200)
            if let fit, fit.slope > 0 {
                Text("Each extra \(count == .exercises ? "exercise" : "set") adds about \(WorkoutTime.text(minutes: fit.slope)).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .powerJackGroupedCard()
        .animation(.default, value: count)
    }

    /// Least-squares line through the points. Nil when every point has the same x.
    static func fit(_ points: [(Double, Double)]) -> (base: Double, slope: Double)? {
        guard points.count > 1 else { return nil }
        let n = Double(points.count)
        let mx = points.map(\.0).reduce(0, +) / n, my = points.map(\.1).reduce(0, +) / n
        let sxx = points.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }
        guard sxx > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / sxx
        return (my - slope * mx, slope)
    }
}
