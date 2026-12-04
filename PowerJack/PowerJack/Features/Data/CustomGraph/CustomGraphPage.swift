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
    @State private var naming = false
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(history: StudyHistory, savedID: UUID?) {
        self.history = history
        _savedID = State(initialValue: savedID)
    }

    private var saved: [SavedGraph] { CustomGraphStore.saved(savedData) }
    private var savedGraph: SavedGraph? { savedID.flatMap { id in saved.first { $0.id == id } } }

    /// The graph on screen. Changing it writes straight back to the saved graph or the unsaved one.
    private var config: GraphConfig {
        get { savedGraph?.config ?? CustomGraphStore.scratch(scratchData) }
        nonmutating set {
            if let savedID {
                var all = saved
                guard let index = all.firstIndex(where: { $0.id == savedID }) else { return }
                all[index].config = newValue
                savedData = CustomGraphStore.encode(all)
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
                                unit: history.unit, calendar: history.calendar)
        ChartPage(range: nil) {
            Text(graph.title).font(.title2.bold())
            Text(scope(config)).font(.subheadline).foregroundStyle(.secondary)
        } content: {
            spanPicker
            if config.span == .dates { fixedDates(config) }
            CustomGraphFigure(graph: graph)
                .animation(.snappy(duration: 0.3), value: graph)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(graph.notes, id: \.self) { Text($0) }
                Text(GraphMeaning.oneSide)
            }
            .font(.footnote).foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.7)
            controls(config.settings)
        } actions: {
            saveActions(graph)
        }
        .navigationTitle(savedGraph?.name ?? "Custom Graph").navigationBarTitleDisplayMode(.inline)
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
        } else {
            // The page carries on as the saved chart, and Custom Graph starts blank next time.
            savedID = CustomGraphStore.save(config, named: chosen, saved: &savedData, scratch: &scratchData)
        }
    }

    // MARK: Dates

    private var spanPicker: some View {
        Picker("Range", selection: pick(\.span)) {
            ForEach(GraphSpan.allCases) { Text($0.shortLabel).tag($0).accessibilityLabel($0.label) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("data.customGraph.span")
    }

    private func fixedDates(_ config: GraphConfig) -> some View {
        let (from, to) = config.dates(today: history.today, calendar: history.calendar)
        return HStack {
            DatePicker("From", selection: Binding(get: { from }, set: { pick(\.from).wrappedValue = $0 }),
                       in: ...to, displayedComponents: .date)
            Spacer(minLength: 16)
            DatePicker("To", selection: Binding(get: { to }, set: { pick(\.to).wrappedValue = $0 }),
                       in: from...max(from, history.today), displayedComponents: .date)
        }
        .font(.subheadline)
        .labelsHidden()
        .overlay(alignment: .center) { Text("–").foregroundStyle(.secondary) }
    }

    /// "Last 3 months · All exercises".
    private func scope(_ config: GraphConfig) -> String {
        "\(config.spanName(today: history.today, calendar: history.calendar)) · \(filterName(config.settings.filter))"
    }

    // MARK: Controls

    private func controls(_ settings: GraphSettings) -> some View {
        VStack(spacing: 0) {
            Picker("Chart type", selection: pick(\.settings.style)) {
                ForEach(GraphStyle.allCases) { style in
                    Label(style.label, systemImage: style.symbol).labelStyle(.iconOnly).tag(style)
                        .accessibilityLabel(style.label)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)
            .accessibilityIdentifier("data.customGraph.style")
            Divider().padding(.leading, 16)
            row("Show", id: "metric") {
                described(metric, aToZ(GraphMetric.allCases, \.label), title: \.label, meaning: \.meaning, symbol: \.symbol)
            }
            Divider().padding(.leading, 16)
            row("By", id: "axis") {
                described(axis, aToZ(GraphAxis.perSet, \.label), title: \.label, meaning: \.meaning, symbol: \.symbol,
                          more: ("Per workout", aToZ(GraphSettings.perWorkoutAxes(for: settings.metric), \.shortLabel)),
                          itemTitle: \.shortLabel)
            }
            Divider().padding(.leading, 16)
            row("Color by", id: "grouping") {
                described(pick(\.settings.grouping), GraphGrouping.choices(for: settings.axis),
                          title: \.label, meaning: \.meaning, symbol: \.symbol)
                    .disabled(settings.style == .pie)
            }
            Divider().padding(.leading, 16)
            row("Filter", id: "filter") { filterPicker }
        }
        .powerJackGroupedCard()
    }

    /// A metric that's already along the bottom moves the bottom back to dates.
    private var metric: Binding<GraphMetric> {
        Binding(get: { config.settings.metric }, set: { metric in
            var updated = config
            updated.settings.metric = metric
            if updated.settings.axis.metric == metric { updated.settings.axis = .date }
            config = updated
        })
    }

    /// A new axis drops coloring by the same thing, so the control shows what the graph draws.
    private var axis: Binding<GraphAxis> {
        Binding(get: { config.settings.axis }, set: { axis in
            var updated = config
            updated.settings.axis = axis
            if !GraphGrouping.choices(for: axis).contains(updated.settings.grouping) { updated.settings.grouping = .none }
            config = updated
        })
    }

    private func row(_ title: String, id: String, @ViewBuilder picker: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            picker().pickerStyle(.menu).labelsHidden().fixedSize()
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(minHeight: 48)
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
            if let more {
                Section(more.0) { choices(selection, more.1, title: itemTitle, meaning: meaning, symbol: symbol) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title(selection.wrappedValue))
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
        }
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

    private var filterPicker: some View {
        Picker("Filter", selection: pick(\.settings.filter)) {
            Text("None").tag(GraphFilter.all)
            Section("Muscles") {
                ForEach(aToZ(muscles, \.rawValue)) { Text($0.rawValue.capitalized).tag(GraphFilter.muscle($0)) }
            }
            Section("Exercises") {
                ForEach(lifts, id: \.key) { Text($0.name).tag(GraphFilter.lift($0.key)) }
            }
        }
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
        switch filter {
        case .all: "All exercises"
        case .muscle(let muscle): muscle.rawValue.capitalized
        case .lift(let key): GraphSet.sets(in: history).first { $0.key == key }?.lift ?? "One exercise"
        }
    }
}
