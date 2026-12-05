import SwiftUI

/// A one-screen sandbox: pick what goes up the side and along the bottom, the dates, the colors and the
/// chart type, and the graph redraws as each pick changes. The unsaved graph is remembered for next time,
/// and any graph can be saved to the gallery. A saved graph keeps every change made on its page.
struct CustomGraphPage: View {
    let history: StudyHistory
    /// The saved graph this page shows, or nil for the unsaved one the Custom Graph tile opens.
    /// Saving turns the page into the saved graph's page.
    @State private var savedID: UUID?

    @AppStorage(CustomGraphStore.scratchKey) private var scratchData = Data()
    @AppStorage(CustomGraphStore.savedKey) private var savedData = Data()
    @State private var searchDraft: GraphConfig?
    @State private var filtering = false
    @State private var naming = false
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(history: StudyHistory, savedID: UUID?, searchDraft: GraphConfig? = nil) {
        self.history = history
        _savedID = State(initialValue: savedID)
        _searchDraft = State(initialValue: searchDraft)
    }

    private var saved: [SavedGraph] { CustomGraphStore.saved(savedData) }
    private var savedGraph: SavedGraph? { savedID.flatMap { id in saved.first { $0.id == id } } }

    /// The graph on screen. Changing it writes straight back to the saved graph or the unsaved one.
    private var config: GraphConfig {
        get { savedGraph?.config ?? searchDraft ?? CustomGraphStore.scratch(scratchData) }
        nonmutating set {
            if let savedID {
                var all = saved
                guard let index = all.firstIndex(where: { $0.id == savedID }) else { return }
                all[index].config = newValue
                savedData = CustomGraphStore.encode(all)
            } else if searchDraft != nil {
                searchDraft = newValue
            } else {
                scratchData = CustomGraphStore.encode(newValue)
            }
        }
    }

    private func pick<Value>(_ path: WritableKeyPath<GraphConfig, Value>) -> Binding<Value> {
        Binding(get: { config[keyPath: path] }, set: { var updated = config; updated[keyPath: path] = $0; config = updated })
    }

    var body: some View {
        let config = config
        let graph = CustomGraph(sets: GraphSet.sets(in: history), settings: config.settings,
                                interval: config.interval(today: history.today, calendar: history.calendar),
                                unit: history.unit, calendar: history.calendar, today: history.today)
        ChartPage(range: nil) {
            Text(graph.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(scope(config)).font(.subheadline).foregroundStyle(.primary.opacity(0.75))
        } content: {
            spanPicker
            if config.span == .dates { fixedDates(config) }
            CustomGraphFigure(graph: graph)

            if !graph.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let highlight = graph.highlight {
                        Text(highlight).font(.subheadline.weight(.semibold))
                    }
                    Text(graph.coverage)
                    ForEach(graph.notes, id: \.self) { Text($0) }
                    if graph.settings.metric == .reps || graph.settings.metric == .weightMoved ||
                        [.reps, .eachSetReps, .workoutReps, .workoutMoved].contains(graph.settings.axis) {
                        Text(GraphMeaning.oneSide)
                    }
                }
                .font(.footnote)
            }

            controls(graph.settings)
            if !graph.isEmpty { GraphValues(graph: graph) }
        } actions: {
            saveActions(graph)
        }
        .navigationTitle(savedGraph?.name ?? "Custom Graph").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $filtering) { filterSheet }
        .sensoryFeedback(.selection, trigger: config.settings)
        .alert(savedID == nil ? "Save Chart" : "Rename Chart", isPresented: $naming) {
            TextField("Name", text: $name)
                // Return saves too, once there's a name.
                .onSubmit {
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    commitName(fallback: graph.title)
                    naming = false
                }
            Button("Cancel", role: .cancel) {}
            Button(savedID == nil ? "Save" : "Rename") { commitName(fallback: graph.title) }
        } message: {
            if savedID == nil { Text("It shows with your charts, just before Custom Graph.") }
        }
        .accessibilityIdentifier("data.customGraph")
    }

    // MARK: Saving

    @ViewBuilder private func saveActions(_ graph: CustomGraph) -> some View {
        if let savedGraph {
            Button(savedGraph.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                   systemImage: savedGraph.isFavorite ? "star.fill" : "star") {
                CustomGraphStore.toggleFavorite(savedGraph.id, in: &savedData)
            }
            .accessibilityIdentifier("data.customGraph.favorite")
            Menu {
                Button("Rename", systemImage: "pencil") {
                    name = savedGraph.name
                    naming = true
                }
                Button("Delete Chart", systemImage: "trash", role: .destructive) {
                    savedData = CustomGraphStore.encode(saved.filter { $0.id != savedGraph.id })
                    dismiss()
                }
            } label: {
                Label("Chart actions", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("data.customGraph.actions")
        } else {
            Button("Save Chart", systemImage: "bookmark") {
                name = graph.title
                naming = true
            }
            .accessibilityIdentifier("data.customGraph.save")
        }
    }

    private func commitName(fallback: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = trimmed.isEmpty ? fallback : trimmed
        if let savedID {
            var all = saved
            guard let index = all.firstIndex(where: { $0.id == savedID }) else { return }
            all[index].name = chosen
            savedData = CustomGraphStore.encode(all)
        } else if searchDraft != nil {
            savedID = CustomGraphStore.save(config, named: chosen, saved: &savedData)
            searchDraft = nil
        } else {
            // The page carries on as the saved chart, and Custom Graph starts blank next time.
            savedID = CustomGraphStore.save(config, named: chosen, saved: &savedData, scratch: &scratchData)
        }
    }

    // MARK: Dates

    @ViewBuilder private var spanPicker: some View {
        if typeSize.isAccessibilitySize {
            row("Date range", id: "span", value: config.span.label) {
                optionMenu(pick(\.span), choices: GraphSpan.allCases, label: \.label)
            }
            .powerJackGroupedCard()
        } else {
            Picker("Date range", selection: pick(\.span)) {
                ForEach(GraphSpan.allCases) { Text($0.shortLabel).tag($0).accessibilityLabel($0.label) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("data.customGraph.span")
        }
    }

    private func fixedDates(_ config: GraphConfig) -> some View {
        let (from, to) = config.dates(today: history.today, calendar: history.calendar)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            dateControl("From", selection: Binding(get: { from }, set: { pick(\.from).wrappedValue = $0 }),
                        in: Date.distantPast...to)
            if !typeSize.isAccessibilitySize { Text("–").accessibilityHidden(true) }
            dateControl("To", selection: Binding(get: { to }, set: { pick(\.to).wrappedValue = $0 }),
                        in: from...max(from, to, history.today))
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
    }

    private func dateControl(_ title: String, selection: Binding<Date>, in range: ClosedRange<Date>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if typeSize.isAccessibilitySize { Text(title).accessibilityHidden(true) }
            DatePicker(title, selection: selection, in: range, displayedComponents: .date)
                .labelsHidden()
        }
    }

    private func scope(_ config: GraphConfig) -> String {
        let span = config.spanName(today: history.today, calendar: history.calendar)
        let filter = config.settings.filter
        let names = (filter.muscles.map { $0.rawValue.capitalized } + filter.exercises.map(history.exerciseName(for:)))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let subjects = names.prefix(3).formatted(.list(type: .and))
        let others = names.count > 3 ? " + \(names.count - 3) more" : ""
        return "\(span) · \(names.isEmpty ? "All exercises" : subjects + others)"
    }

    // MARK: Controls

    private func controls(_ settings: GraphSettings) -> some View {
        VStack(spacing: 0) {
            if settings.availableStyles.count == 1 {
                LabeledContent("Chart type", value: settings.style.label)
                    .padding(16)
                    .accessibilityIdentifier("data.customGraph.style")
            } else if typeSize.isAccessibilitySize {
                row("Chart type", id: "style", value: settings.style.label) {
                    optionMenu(chartStyle, choices: settings.availableStyles, label: \.label)
                }
            } else {
                Picker("Chart type", selection: chartStyle) {
                    ForEach(settings.availableStyles) { style in
                        Label(style.label, systemImage: style.symbol).labelStyle(.iconOnly).tag(style)
                            .accessibilityLabel(style.label)
                    }
                }
                .pickerStyle(.segmented)
                .padding(12)
                .accessibilityIdentifier("data.customGraph.style")
            }
            Divider().padding(.leading, 16)
            row("Show", id: "metric", value: settings.metric.label) {
                described(metric, aToZ(GraphMetric.allCases, \.label), title: \.label, meaning: \.meaning, symbol: \.symbol)
            }
            Divider().padding(.leading, 16)
            row("By", id: "axis", value: settings.axis.label) {
                described(axis, aToZ(GraphSettings.perSetAxes(for: settings.metric), \.label), title: \.label, meaning: \.meaning, symbol: \.symbol,
                          more: ("Per workout", aToZ(GraphSettings.perWorkoutAxes(for: settings.metric), \.shortLabel)),
                          itemTitle: \.shortLabel)
            }
            if settings.axis == .date {
                Divider().padding(.leading, 16)
                row("Interval", id: "interval", value: settings.dateInterval?.rawValue.capitalized ?? "Automatic") {
                    optionMenu(pick(\.settings.dateInterval), choices: [nil] + GraphInterval.allCases.map(Optional.some)) {
                        $0?.rawValue.capitalized ?? "Automatic"
                    }
                }
            }
            Divider().padding(.leading, 16)
            row("Color by", id: "grouping", value: settings.grouping.label) {
                described(Binding(get: { settings.grouping }, set: { pick(\.settings.grouping).wrappedValue = $0 }),
                          GraphGrouping.choices(for: settings.axis),
                          title: \.label, meaning: \.meaning, symbol: \.symbol)
                    .disabled(settings.style == .pie)
            }
            Divider().padding(.leading, 16)
            row("Filter", id: "filter", value: filterName(settings.filter)) {
                Button { filtering = true } label: {
                    Text(filterName(settings.filter))
                        .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 12)
                        .frame(minHeight: 44)
                }
            }
        }
        .powerJackGroupedCard()
    }

    /// A metric that's already along the bottom moves the bottom back to dates.
    private var metric: Binding<GraphMetric> {
        Binding(get: { config.settings.metric }, set: { metric in
            var updated = config
            updated.settings.metric = metric
            if updated.settings.axis.metric == metric { updated.settings.axis = .date }
            updated.settings = updated.settings.resolved
            config = updated
        })
    }

    /// A new axis drops coloring by the same thing, so the control shows what the graph draws.
    private var axis: Binding<GraphAxis> {
        Binding(get: { config.settings.resolved.axis }, set: { axis in
            var updated = config
            updated.settings.axis = axis
            updated.settings = updated.settings.resolved
            config = updated
        })
    }

    private var chartStyle: Binding<GraphStyle> {
        Binding(get: { config.settings.resolved.style }, set: { pick(\.settings.style).wrappedValue = $0 })
    }

    /// The selected value can wrap independently of the native menu's single-line control.
    private func optionMenu<Value: Hashable>(_ selection: Binding<Value>, choices: [Value],
                                             label: @escaping (Value) -> String) -> some View {
        Menu {
            Picker("", selection: selection) {
                ForEach(choices, id: \.self) { value in Text(label(value)).tag(value) }
            }
            .pickerStyle(.inline)
        } label: {
            selectionLabel(label(selection.wrappedValue))
        }
    }

    private func row(_ title: String, id: String, value: String, @ViewBuilder picker: () -> some View) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(title).accessibilityHidden(true)
            if !stacked { Spacer(minLength: 4) }
            picker().pickerStyle(.menu).labelsHidden()
                .multilineTextAlignment(stacked ? .leading : .trailing)
                .accessibilityLabel(title)
                .accessibilityValue(value)
        }
        .padding(.leading, 16).padding(.trailing, stacked ? 16 : 4)
        .padding(.vertical, stacked ? 8 : 0)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .accessibilityIdentifier("data.customGraph.\(id)")
    }

    /// A menu laid out like the workout menu: icon, name and a one-line subtitle for each choice. Picker items
    /// drop subtitles, so each choice is a button, the chosen one shows a checkmark in place of its icon, and the
    /// menu's own button shows only the chosen title.
    private func described<Item: Hashable>(_ selection: Binding<Item>, _ items: [Item],
                                           title: @escaping (Item) -> String, meaning: @escaping (Item) -> String,
                                           symbol: @escaping (Item) -> String, more: (String, [Item])? = nil,
                                           itemTitle: ((Item) -> String)? = nil) -> some View {
        let itemTitle = itemTitle ?? title
        return Menu {
            choices(selection, items, title: itemTitle, meaning: meaning, symbol: symbol)
            if let more, !more.1.isEmpty {
                Section(more.0) { choices(selection, more.1, title: itemTitle, meaning: meaning, symbol: symbol) }
            }
        } label: {
            selectionLabel(title(selection.wrappedValue))
        }
    }

    private func selectionLabel(_ value: String) -> some View {
        HStack(spacing: 4) {
            Text(value).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
        }
        .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 12)
        .frame(minHeight: 44)
    }

    private func choices<Item: Hashable>(_ selection: Binding<Item>, _ items: [Item],
                                         title: @escaping (Item) -> String, meaning: @escaping (Item) -> String,
                                         symbol: @escaping (Item) -> String) -> some View {
        ForEach(items, id: \.self) { item in
            Button {
                selection.wrappedValue = item
            } label: {
                Label(title(item), systemImage: selection.wrappedValue == item ? "checkmark" : symbol(item))
                Text(meaning(item))
            }
        }
    }

    /// Menu choices A to Z, so a long list is easy to scan.
    private func aToZ<Item>(_ items: [Item], _ name: (Item) -> String) -> [Item] {
        items.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    // MARK: Lifts

    private var filterSheet: some View {
        NavigationStack {
            List {
                Button("All exercises") { pick(\.settings.filter).wrappedValue = .all }
                Section("Muscles") {
                    ForEach(aToZ(muscles, \.rawValue)) { muscle in
                        filterChoice(muscle.rawValue.capitalized, muscle, in: \.muscles)
                    }
                }
                Section("Exercises") {
                    ForEach(lifts, id: \.key) { lift in filterChoice(lift.name, lift.key, in: \.exercises) }
                }
            }
            .navigationTitle("Include sets from")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { filtering = false } }
        }
    }

    private func filterChoice<Value: Hashable>(_ name: String, _ value: Value,
                                                in path: WritableKeyPath<GraphFilter, Set<Value>>) -> some View {
        let filter = config.settings.filter
        let selected = filter[keyPath: path].contains(value)
        return Button {
            var updated = filter
            if selected { updated[keyPath: path].remove(value) }
            else { updated[keyPath: path].insert(value) }
            pick(\.settings.filter).wrappedValue = updated
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var muscles: [Muscle] {
        let trained = Set(GraphSet.sets(in: history).compactMap(\.muscle))
        return Muscle.displayOrder.filter(trained.contains)
    }

    /// Every lift with a logged set, A to Z.
    private var lifts: [(key: String, name: String)] {
        var names: [String: String] = [:]
        for set in GraphSet.sets(in: history) { names[set.key] = set.lift }
        return names.map { (key: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func filterName(_ filter: GraphFilter) -> String {
        let count = filter.muscles.count + filter.exercises.count
        if count > 1 { return "\(count) selected" }
        if let muscle = filter.muscles.first { return muscle.rawValue.capitalized }
        if let key = filter.exercises.first { return history.exerciseName(for: key) }
        return "All exercises"
    }
}
