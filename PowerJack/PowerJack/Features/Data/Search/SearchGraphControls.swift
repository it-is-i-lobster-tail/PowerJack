import SwiftUI

/// The interpretation belongs to this search result. Each control updates the same configuration
/// that drives the plot and the graph opened in the full editor.
struct SearchGraphControls: View {
    @Binding var config: GraphConfig
    let history: StudyHistory
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case scope, dates
        var id: Self { self }
    }

    var body: some View {
        let settings = config.settings.resolved
        let measures = GraphMetric.allCases.map { metric in
            var option = settings
            option.metric = metric
            return option.resolved
        }.sorted { $0.measureLabel.localizedStandardCompare($1.measureLabel) == .orderedAscending }
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8, alignment: .topLeading),
                            count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            Menu {
                ForEach(measures, id: \.metric) { option in
                    Button {
                        config.settings = option
                    } label: {
                        Label(option.measureLabel, systemImage: settings.metric == option.metric ? "checkmark" : option.metric.symbol)
                        Text(option.axis == .eachSetReps && option.metric == .heaviest ? "Logged load for each set" : option.metric.meaning)
                    }
                }
            } label: {
                control("Measure", value: settings.measureLabel)
            }
            .accessibilityIdentifier("data.searchGraph.metric")

            Button { sheet = .scope } label: {
                control("Include", value: config.filterSummary(in: history))
            }
            .accessibilityIdentifier("data.searchGraph.scope")

            Menu {
                ForEach(GraphSpan.allCases) { span in
                    Button {
                        if span == .dates { sheet = .dates } else { config.span = span }
                    } label: {
                        if config.span == span { Label(span.label, systemImage: "checkmark") }
                        else { Text(span.label) }
                    }
                }
            } label: {
                control("Date range", value: config.spanName(today: history.today, calendar: history.calendar))
            }
            .accessibilityIdentifier("data.searchGraph.range")

            Menu {
                Section("Group by") {
                    axisChoice(.date, name: "Date (automatic)")
                    ForEach(GraphInterval.allCases, id: \.self) { interval in
                        axisChoice(.date, interval: interval, name: interval.rawValue.capitalized)
                    }
                    ForEach([GraphAxis.weekday, .lift, .muscle]) { axis in axisChoice(axis, name: axis.label) }
                    Menu("Set measurements") {
                        ForEach(GraphSettings.perSetAxes(for: settings.metric).filter(\.isNumber)) { axis in
                            axisChoice(axis, name: axis.label)
                        }
                    }
                    let axes = GraphSettings.perWorkoutAxes(for: settings.metric)
                    if !axes.isEmpty {
                        Menu("Workout measurements") {
                            ForEach(axes) { axis in axisChoice(axis, name: axis.shortLabel) }
                        }
                    }
                }
                Menu("Split series") {
                    ForEach(GraphGrouping.choices(for: settings.axis)) { grouping in
                        Button {
                            var updated = settings
                            if updated.style == .pie && grouping != .none { updated.style = .bar }
                            updated.grouping = grouping
                            config.settings = updated.resolved
                        } label: {
                            Label(grouping.label, systemImage: grouping == settings.grouping ? "checkmark" : grouping.symbol)
                        }
                    }
                }
            } label: {
                let axis = settings.axis == .date ? settings.dateInterval?.rawValue.capitalized ?? "Date (automatic)" : settings.axis.label
                control("Group by", value: settings.grouping == .none ? axis : "\(axis) · \(settings.grouping.label)")
            }
            .accessibilityIdentifier("data.searchGraph.grouping")
        }
        .buttonStyle(.plain)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .scope: GraphScopeSheet(config: $config, history: history)
            case .dates: GraphDateSheet(config: $config, history: history)
            }
        }
    }

    private func control(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.caption).foregroundStyle(.primary.opacity(0.72))
            Text(value).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value)
    }

    private func axisChoice(_ axis: GraphAxis, interval: GraphInterval? = nil, name: String) -> some View {
        let settings = config.settings.resolved
        let selected = settings.axis == axis && (axis != .date || settings.dateInterval == interval)
        return Button {
            var updated = settings
            updated.axis = axis
            if axis == .date { updated.dateInterval = interval }
            // A per-set or per-workout relationship forced a scatterplot. Once the user switches
            // to an aggregation, choose a suitable starting style for that new view.
            if settings.availableStyles == [.scatter], updated.availableStyles.count > 1 {
                updated.style = axis == .date && !updated.metric.countsActivity ? .line : .bar
            }
            config.settings = updated.resolved
        } label: {
            Label(name, systemImage: selected ? "checkmark" : axis.symbol)
        }
    }
}

extension GraphConfig {
    /// The same working-set constraints are visible in search and when the graph is reopened.
    func filterSummary(in history: StudyHistory) -> String {
        let filter = settings.filter
        let names = (filter.muscles.map { $0.rawValue.capitalized } + filter.exercises.map(history.exerciseName(for:)))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var subjects = names.isEmpty ? "All exercises" : names.prefix(3).formatted(.list(type: .or))
        if names.count > 3 { subjects += " + \(names.count - 3) more" }
        if let exact = settings.setFilter { subjects += " · " + exact.description(unit: history.unit) }
        return subjects
    }
}

/// Includes every selected subject, then applies the exact-set constraints across that scope.
struct GraphScopeSheet: View {
    @Binding var config: GraphConfig
    private let sets: [GraphSet]
    private let unit: WeightUnit
    private let muscles: [Muscle]
    private let lifts: [(key: String, name: String)]
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    init(config: Binding<GraphConfig>, history: StudyHistory) {
        _config = config
        sets = GraphSet.sets(in: history)
        unit = history.unit
        let filter = config.wrappedValue.settings.filter
        var knownMuscles = filter.muscles
        var liftNames = Dictionary(uniqueKeysWithValues: filter.exercises.map { ($0, history.exerciseName(for: $0)) })
        for set in sets {
            if let muscle = set.muscle { knownMuscles.insert(muscle) }
            liftNames[set.key] = set.lift
        }
        muscles = knownMuscles.sorted { $0.rawValue.localizedStandardCompare($1.rawValue) == .orderedAscending }
        lifts = liftNames.map { (key: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let filter = config.settings.filter
        NavigationStack {
            List {
                if search.isEmpty {
                    Section("Working sets") {
                        ExactSetFilterControls(filter: $config.settings.setFilter, sets: sets, unit: unit)
                    }
                    Button { config.settings.filter = .all } label: {
                        choiceLabel("All exercises", selected: filter == .all)
                    }
                    .accessibilityAddTraits(filter == .all ? .isSelected : [])
                }
                let matchingMuscles = muscles.filter { matches($0.rawValue) }
                if !matchingMuscles.isEmpty {
                    Section("Muscles") {
                        ForEach(matchingMuscles) { muscle in
                            choice(muscle.rawValue.capitalized, value: muscle, selection: $config.settings.filter.muscles)
                        }
                    }
                }
                let matchingLifts = lifts.filter { matches($0.name) }
                if !matchingLifts.isEmpty {
                    Section("Exercises") {
                        ForEach(matchingLifts, id: \.key) { key, name in
                            choice(name, value: key, selection: $config.settings.filter.exercises)
                        }
                    }
                }
                if !search.isEmpty, matchingLifts.isEmpty, matchingMuscles.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Find an exercise or muscle")
            .navigationTitle("Include sets from").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func matches(_ name: String) -> Bool { search.isEmpty || name.localizedStandardContains(search) }

    private func choice<T: Hashable>(_ name: String, value: T, selection: Binding<Set<T>>) -> some View {
        let selected = selection.wrappedValue.contains(value)
        return Button {
            if selected { selection.wrappedValue.remove(value) } else { selection.wrappedValue.insert(value) }
        } label: { choiceLabel(name, selected: selected) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choiceLabel(_ name: String, selected: Bool) -> some View {
        HStack {
            Text(name).foregroundStyle(.primary)
            Spacer()
            if selected { Image(systemName: "checkmark") }
        }
    }
}

private struct GraphDateSheet: View {
    @Binding var config: GraphConfig
    let history: StudyHistory
    @Environment(\.dismiss) private var dismiss
    @State private var from: Date
    @State private var to: Date

    init(config: Binding<GraphConfig>, history: StudyHistory) {
        _config = config
        self.history = history
        let current = config.wrappedValue
        let dates = current.dates(today: history.today, calendar: history.calendar)
        let range = current.interval(today: history.today, calendar: history.calendar)
        let firstLoggedDay = current.span == .all && current.from == nil
            ? history.sessions.lazy.filter { !$0.done.isEmpty }.map(\.date).min() : nil
        let first = range?.start ?? firstLoggedDay.map(history.calendar.startOfDay(for:)) ?? dates.from
        let last = range.map { history.calendar.startOfDay(for: $0.end.addingTimeInterval(-1)) } ?? dates.to
        _from = State(initialValue: min(first, last))
        _to = State(initialValue: max(first, last))
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("From", selection: $from, in: Date.distantPast...to, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from...max(from, to, history.today), displayedComponents: .date)
            }
            .navigationTitle("Fixed dates").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        var updated = config
                        updated.span = .dates
                        updated.from = from
                        updated.to = to
                        config = updated
                        dismiss()
                    }
                }
            }
        }
        .environment(\.calendar, history.calendar)
        .environment(\.timeZone, history.calendar.timeZone)
    }
}
