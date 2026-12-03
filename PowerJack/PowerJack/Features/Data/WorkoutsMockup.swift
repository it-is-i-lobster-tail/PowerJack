import Charts
import SwiftUI

// PROTOTYPE: two looks for the Workouts chart, for the owner to pick from. Not for a PR as is.

/// Which look the Workouts tile and page use while the prototypes are compared.
enum WorkoutsMockup: String, CaseIterable, Identifiable {
    case time, streak, current
    static let storageKey = "data.workoutsMockup"
    var id: Self { self }
    var label: String {
        switch self {
        case .streak: "Streak"
        case .time: "Time"
        case .current: "Current"
        }
    }
}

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
    /// Finished workouts on each day, keyed by the day's start.
    let days: [Date: Int]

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
        days = Dictionary(grouping: sessions) { history.calendar.startOfDay(for: $0.date) }.mapValues(\.count)
    }

    func weekStart(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
    private func week(_ date: Date, plus weeks: Int) -> Date {
        calendar.date(byAdding: .weekOfYear, value: weeks, to: date) ?? date
    }

    private var trainedWeeks: Set<Date> { Set(days.keys.map(weekStart)) }

    /// Whole weeks in a row with at least one workout. This week counts once trained, but an empty
    /// week in progress doesn't break the run.
    var weeksInARow: Int {
        let trained = trainedWeeks
        var cursor = weekStart(today)
        if !trained.contains(cursor) { cursor = week(cursor, plus: -1) }
        var count = 0
        while trained.contains(cursor) {
            count += 1
            cursor = week(cursor, plus: -1)
        }
        return count
    }

    var longestRun: Int {
        var best = 0, run = 0
        var previous: Date?
        for start in trainedWeeks.sorted() {
            run = previous.map { week($0, plus: 1) == start } == true ? run + 1 : 1
            best = max(best, run)
            previous = start
        }
        return best
    }

    var thisWeek: Int { sessions.filter { weekStart($0.date) == weekStart(today) }.count }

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

    /// The last `count` weeks, ending with this one.
    func lastWeeks(_ count: Int) -> [Date] {
        weeks(from: week(weekStart(today), plus: -(count - 1)))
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
    /// Where workout time went, by muscle group, muscle and exercise. Each set gets the time since the
    /// set logged before it (or the workout's start), so rest before a set counts toward that set's muscle.
    func timePie(from start: Date) -> StudyPie? {
        let began = Dictionary(workouts.compactMap { w in w.began.map { (w.key, $0) } }, uniquingKeysWith: { a, _ in a })
        let shown = sessions.filter { $0.date >= start && $0.date <= today && $0.primary != nil }
        var seconds: [String: Int] = [:]
        func id(_ session: StudySession) -> String { "\(session.workout)#\(session.slot)#\(session.key)" }
        for (workout, lifts) in Dictionary(grouping: shown, by: \.workout) {
            let logged = lifts.flatMap { lift in
                (lift.warmups + lift.sets).filter { $0.status == .complete }.compactMap { set in set.logged.map { (id(lift), $0) } }
            }.sorted { $0.1 < $1.1 }
            var previous = began[workout]
            for (lift, date) in logged {
                if let previous {
                    // A long gap is a pause or a forgotten check-off, not training time.
                    seconds[lift, default: 0] += Int(min(900, max(0, date.timeIntervalSince(previous))))
                }
                previous = date
            }
        }
        let pie = musclePie("Time spent", .time, parts: muscleParts, shown) { seconds[id($0)] ?? 0 }
        return pie.total > 0 ? pie : nil
    }
}

enum WorkoutTime {
    /// "2h 41m" or "53m".
    static func text(minutes: Double) -> String {
        Duration.seconds((minutes * 60).rounded()).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

// MARK: - Option 1: streak and training-day grid

/// Days down, weeks across. A filled dot is a day with a finished workout.
struct TrainingDotGrid: View {
    let calendar: TrainingCalendar
    let weeks: [Date]
    var compact = false
    @Environment(\.colorScheme) private var scheme

    private var weekdays: [Int] {
        (0..<7).map { (calendar.calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        let labelWidth: CGFloat = compact ? 0 : 14
        GeometryReader { proxy in
            let columns = CGFloat(max(1, weeks.count))
            let monthRow: CGFloat = compact ? 0 : 18
            let cell = min((proxy.size.width - labelWidth) / columns, (proxy.size.height - monthRow) / 7)
            VStack(alignment: .leading, spacing: 0) {
                if !compact { months(cell: cell, leading: labelWidth).frame(height: monthRow, alignment: .top) }
                HStack(alignment: .top, spacing: 0) {
                    if !compact {
                        VStack(spacing: 0) {
                            ForEach(weekdays, id: \.self) { day in
                                Text(calendar.calendar.veryShortWeekdaySymbols[day - 1])
                                    .font(.system(size: min(11, cell * 0.6)))
                                    .foregroundStyle(.secondary)
                                    .frame(width: labelWidth, height: cell, alignment: .leading)
                            }
                        }
                    }
                    ForEach(weeks, id: \.self) { week in
                        VStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { offset in
                                dot(on: calendar.calendar.date(byAdding: .day, value: offset, to: week) ?? week, cell: cell)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(calendar.sessions(in: weeks).count) workouts over \(weeks.count) weeks")
    }

    private func dot(on day: Date, cell: CGFloat) -> some View {
        let count = calendar.days[calendar.calendar.startOfDay(for: day)] ?? 0
        let future = day > calendar.today
        let color = ChartPalette.primary(scheme)
        return Circle()
            .fill(count > 0 ? AnyShapeStyle(color) : AnyShapeStyle(Color.primary.opacity(future ? 0 : 0.08)))
            .padding(cell * (count > 0 ? 0.14 : 0.24))
            .frame(width: cell, height: cell)
    }

    /// A month's short name over the week it starts in.
    private func months(cell: CGFloat, leading: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                let end = calendar.calendar.date(byAdding: .day, value: 6, to: week) ?? week
                let month = calendar.calendar.component(.month, from: end)
                if index == 0 || calendar.calendar.component(.month, from: weeks[index - 1].addingTimeInterval(6 * 86_400)) != month {
                    Text(calendar.calendar.shortMonthSymbols[month - 1])
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize()
                        .offset(x: leading + CGFloat(index) * cell)
                }
            }
        }
    }
}

struct StreakTileFigure: View {
    let calendar: TrainingCalendar
    var body: some View { TrainingDotGrid(calendar: calendar, weeks: calendar.lastWeeks(13), compact: true) }
}

struct StreakPageContent: View {
    let calendar: TrainingCalendar
    let range: ChartRange

    var body: some View {
        let weeks = calendar.weeks(in: range)
        let count = calendar.sessions(in: weeks).count
        let perWeek = Double(count) / Double(max(1, weeks.count))
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                // Long ranges keep a readable dot size and scroll back from today.
                let cell: CGFloat = 22
                ScrollView(.horizontal) {
                    TrainingDotGrid(calendar: calendar, weeks: weeks)
                        .frame(width: CGFloat(weeks.count) * cell + 14, height: 7 * cell + 18)
                }
                .defaultScrollAnchor(.trailing)
                .scrollIndicators(.hidden)
                .frame(height: 7 * cell + 18)
                Text("Each dot is a day you trained.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(14)
            .powerJackGroupedCard()

            HStack(spacing: 0) {
                stat("\(count)", "workouts")
                stat(perWeek.studyNumber, "a week")
                stat("\(calendar.longestRun)", calendar.longestRun == 1 ? "week best run" : "weeks best run")
            }
            .padding(.vertical, 12)
            .powerJackGroupedCard()
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct StreakHeader: View {
    let calendar: TrainingCalendar
    var body: some View {
        let run = calendar.weeksInARow
        VStack(alignment: .leading, spacing: 4) {
            Text("\(run) \(run == 1 ? "week" : "weeks") in a row")
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(ChartPalette.primary(scheme))
            Text(calendar.thisWeek == 0 ? "No workouts yet this week" :
                    "\(calendar.thisWeek) \(calendar.thisWeek == 1 ? "workout" : "workouts") this week")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
    @Environment(\.colorScheme) private var scheme
}

// MARK: - Option 3: time spent training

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

/// The Workouts tile in a prototype look: name, what it's about, one big number, then its mini chart.
struct WorkoutsMockupTile: View {
    let mockup: WorkoutsMockup
    let calendar: TrainingCalendar

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mockup == .time ? "Workout Time" : "Workouts")
                .font(.subheadline.weight(.semibold))
            Text(subject).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text(headline)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Group {
                if mockup == .time { TimeTileFigure(calendar: calendar) } else { StreakTileFigure(calendar: calendar) }
            }
            .aspectRatio(1.7, contentMode: .fit)
            .padding(.top, 4)
        }
        .foregroundStyle(.primary)
    }

    private var headline: String {
        switch mockup {
        case .time:
            let weeks = calendar.minutesByWeek(calendar.weeks(in: .threeMonths))
            return WorkoutTime.text(minutes: weeks.map(\.minutes).reduce(0, +) / Double(max(1, weeks.count))) + " a week"
        default:
            let run = calendar.weeksInARow
            return "\(run) \(run == 1 ? "week" : "weeks") in a row"
        }
    }

    private var subject: String {
        switch mockup {
        case .time:
            let lengths = calendar.sessions(in: calendar.weeks(in: .threeMonths)).compactMap(\.minutes)
            return "Workouts average " + WorkoutTime.text(minutes: lengths.reduce(0, +) / Double(max(1, lengths.count)))
        default:
            return "Best run \(calendar.longestRun) weeks"
        }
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
