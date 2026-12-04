import SwiftData
import SwiftUI

struct ProgramDataView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.Key.weightUnit) private var unit = WeightUnit.current

    @Query private var programs: [Program]

    @State private var onScreen = false

    var body: some View {
        // Off screen, keep showing the last history, so logging sets elsewhere doesn't rebuild it.
        let history = onScreen ? nil : StudyHistory.latest
        StudyGallery(history: history ?? StudyHistory.current(in: context, unit: unit),
                     plannedPerWeek: programs.active?.workoutsPerWeek)
            .onAppear { onScreen = true }
            .onDisappear { onScreen = false }
    }
}

private struct StudyGallery: View {
    let history: StudyHistory
    /// The active program's workouts per week, for the home's week card.
    let plannedPerWeek: Int?
    @AppStorage(SavedStudyViews.storageKey) private var storedOptions = Data()
    @AppStorage(FavoriteCharts.storageKey) private var storedFavorites = Data()
    @AppStorage(ChartInterest.storageKey) private var storedInterest = Data()
    @AppStorage(CustomGraphStore.savedKey) private var storedGraphs = Data()
    @AppStorage(ChartUsage.storageKey) private var storedUsage = Data()
    @AppStorage(ChartPins.storageKey) private var storedPins = Data()
    /// Each tile's use as of when the gallery last appeared. Tiles never move while the lifter looks at them.
    @State private var usageScores: [String: Double] = [:]
    /// The gallery is being rearranged: every tile jiggles, and any tile can move, also into or out of Favorites.
    @State private var rearranging = false
    /// The tile being dragged, its section, and its chart when it can change sections (saved graphs can't).
    @State private var dragged: (key: String, section: GallerySection, item: ChartTile)?
    /// The tile a drag from the other section would land on, outlined until the drag moves off it.
    @State private var dropTarget: String?
    /// A drag from All charts is over the empty Favorites area.
    @State private var emptyFavoritesTargeted = false
    /// True once the drag is under way. Holding a favorite may open its menu instead, which starts nothing.
    @State private var dragMoving = false
    /// The pins when the drag began. Each hover places the dragged tile from these, so passing over a pinned
    /// tile doesn't move it for good.
    @State private var pinsBeforeDrag = ChartPins()
    /// The chart opened from the gallery, and when its page last came on screen.
    @State private var viewing: (key: String, since: Date?)?

    private let journal = GallerySearchJournal.shared
    private let model = ChartSearchModel.shared
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// True from tapping the search field until Close, so a tap that hides the keyboard keeps the start screen.
    @State private var searchPresented = false
    @State private var recent: [String] = []
    @State private var lastRecorded = ""
    @State private var appliedQuery = ""
    @State private var plan: ChartSearchPlan?
    @State private var results = ChartSearchResults()
    /// The spelling fix the results are for, when the search as typed found nothing.
    @State private var correction: String?
    @State private var cache = ChartResultCache()
    @State private var path = NavigationPath()
    @State private var searchEdits: [GalleryCardID: StudyOptions] = [:]
    /// The charts open in the stack. Unstarring a favorite removes its tile, and its page stays open on this.
    @State private var openCards: [GalleryCardID: GalleryCard] = [:]
    /// The lifts' interest as of the last time the gallery showed. Pages of lift graphs put the most looked at
    /// first, and the order only changes back on the gallery, so graphs never move while the lifter reads them.
    @State private var liftRank: [String: Double] = [:]

    private func save(_ options: StudyOptions, for id: TrainingStudy) {
        if let data = try? SavedStudyViews(data: storedOptions).saving(options, for: id) {
            storedOptions = data
        }
        noteInterest(options)
    }

    /// Remembers what the lifter looks at, so charts they never set up open on it.
    private func noteInterest(_ options: StudyOptions) {
        let interest = ChartInterest(data: storedInterest)
        let updated = interest.noting(options)
        if updated != interest { storedInterest = updated.encoded }
    }
    @Namespace private var zoom
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two tiles a row, or one at large text sizes so names never break mid-word.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 14, alignment: .top),
              count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    /// Everything the results depend on. Search runs when one of these changes, not on every redraw.
    private struct SearchInput: Equatable {
        let text: String
        let plan: ChartSearchPlan?
        let saved: Data
        let interest: Data
        let rank: [String: Double]
        let revision: Int
    }

    private var searchInput: SearchInput {
        SearchInput(text: appliedQuery, plan: plan, saved: storedOptions, interest: storedInterest, rank: liftRank,
                    revision: history.revision)
    }

    /// A search shows its best charts first. The rest wait behind a row.
    private static let shownCharts = 6
    @State private var showsAllCharts = false

    private var favorites: [GalleryCard] {
        FavoriteCharts(data: storedFavorites).cards { cache.result(for: $0, options: $1, in: history, rank: liftRank) }
    }

    var body: some View {
        let searching = !appliedQuery.isEmpty
        let starting = query.isEmpty && searchPresented
        let favorites = searching ? [] : favorites
        let layout = GalleryLayout(results: results, searching: searching, showsAll: showsAllCharts,
                                   limit: Self.shownCharts, favorites: Set(favorites.map(\.id.study)))
        let shown = layout.shown
        let summary = DataSummary.current(for: history, plannedPerWeek: plannedPerWeek)
        let home = !searching && !summary.isEmpty
        return NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if starting {
                        DataSearchStart(recent: recent, ideas: SearchIdeas.make(from: history),
                                        chips: SearchIdeas.chips(from: history), run: run, remove: { text in
                            journal.removeRecent(text)
                            recent.removeAll { $0 == text }
                            lastRecorded = ""
                        }) {
                            journal.clearRecent()
                            recent = []
                            lastRecorded = ""
                        }
                    } else if home {
                        DataHome(summary: summary, unit: history.unit)
                        charts(layout, favorites: favorites, searching: false, belowHome: true)
                    } else {
                        charts(layout, favorites: favorites, searching: searching)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
                // While rearranging, a tap outside the tiles ends it, and a drop between tiles ends the drag.
                .contentShape(.rect)
                .gesture(TapGesture().onEnded(endRearranging), isEnabled: rearranging)
                .onTileDropOutside(endDrag)
            }
            .toolbar {
                if rearranging {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: endRearranging)
                            .accessibilityIdentifier("data.rearrange.done")
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: dragMoving) { _, moving in moving }
            .onChange(of: searchPresented) { endRearranging() }
            .scrollDismissesKeyboard(.interactively)
            // The soft edge stops above the search field, so cards showed through it. A hard edge reaches
            // below the field, keeping it pinned under the title with the cards passing beneath.
            .scrollEdgeEffectStyle(.hard, for: .top)
            .overlay {
                if !starting, searching, results.isEmpty, results.note == nil, results.suggestion == nil, results.scope.isEmpty {
                    ContentUnavailableView.search(text: appliedQuery)
                } else if !starting, !searching, !home, shown.isEmpty, favorites.isEmpty {
                    ContentUnavailableView("No Charts Yet", systemImage: "chart.xyaxis.line",
                                           description: Text("Log a workout or import your history to see charts here."))
                }
            }
            .searchable(text: $query, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Lift, muscle, date, or chart")
            .searchAutocorrects()
            .searchFocused($searchFocused)
            .textInputAutocapitalization(.never)
            .onSubmit(of: .search) { run(query) }
            .onChange(of: searchFocused) { _, focused in
                if focused {
                    recent = journal.suggestions(for: "", limit: DataSearchStart.recentLimit)
                    model.prewarm()
                } else {
                    record()
                }
            }
            .task(id: query) {
                // Search once typing pauses, not on every keystroke. Record a search the lifter stayed on,
                // since a live search can be read without pressing Search.
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                apply(query)
                guard searchFocused, (try? await Task.sleep(for: .milliseconds(1250))) != nil else { return }
                record()
            }
            .onDisappear { record() }
            .onChange(of: searchInput, initial: true) {
                let saved = SavedStudyViews(data: storedOptions)
                (results, correction) = SpellingCorrection.results(
                    for: appliedQuery, vocabulary: { Array(Set(history.sessions.map(\.name))) },
                    isEmpty: { $0.isEmpty && $0.suggestion == nil }
                ) { text in
                    ChartSearch.results(for: ChartQuery(text, history: history), plan: plan,
                                        history: history, saved: saved,
                                        interest: ChartInterest(data: storedInterest), liftRank: liftRank, cache: cache)
                }
            }
            .onChange(of: path.isEmpty, initial: true) { _, onGallery in
                if onGallery {
                    liftRank = ChartInterest(data: storedInterest).liftScores()
                    openCards.removeAll()
                } else {
                    endRearranging()
                }
            }
            .onAppear(perform: refreshOrder)
            .task {
                // Load the embedding model off the main thread, so the first search doesn't wait for it.
                await Task.detached(priority: .utility) { _ = ExerciseTextEncoder.bundled }.value
                _ = ChartIndex.shared
            }
            .task(id: appliedQuery) { await askModel(appliedQuery) }
            .navigationTitle("Data")
            .navigationDestination(for: DataRoute.self) { route in
                switch route {
                case .lift(let key):
                    LiftPage(lift: LiftSummary(key: key, sessions: history.sessions, today: history.today,
                                               calendar: history.calendar), unit: history.unit)
                        .onAppear { noteInterest(StudyOptions(exerciseKeys: [key])) }
                case .muscle(let muscle):
                    MusclePage(muscle: muscle, sessions: history.sessions, today: history.today, calendar: history.calendar)
                case .records:
                    RecordsPage(records: summary.records, unit: history.unit, today: history.today, calendar: history.calendar)
                case .customGraph(let id):
                    let key = id.map(GalleryTileKey.savedGraph) ?? GalleryTileKey.customGraph
                    CustomGraphPage(history: history, savedID: id)
                        .onAppear { pageAppeared(key) }
                        .onDisappear { pageDisappeared(key) }
                }
            }
            .navigationDestination(for: GalleryCardID.self) { id in
                if let card = ([results.answer].compactMap { $0 } + favorites + results.cards).first(where: { $0.id == id })
                    ?? openCards[id] ?? homeCard(id) {
                    let options = searchEdits[id] ?? card.options
                    let source = searchEdits[id] == nil ? card.result
                        : cache.result(for: id.study, options: options, in: history, rank: liftRank)
                    let study = source.presented(as: options.presentation, transpose: options.transpose)
                    let keepsEdits = searching || id.favorite != nil
                    let saved = FavoriteCharts(data: storedFavorites)
                    StudyDetail(study: study, history: history, options: options,
                                saveSearchView: searching && study.question == nil ? { save(options, for: id.study) } : nil,
                                isFavorite: saved.favorite(id.study, options: options) != nil,
                                toggleFavorite: { toggleFavorite(id.study, options: options, name: study.displayTitle) },
                                graphFavorites: GraphFavorites(
                                    starred: saved.starredGraphs(id.study, options: options, keys: study.graphKeys),
                                    toggle: { key, title in
                                        toggleFavorite(id.study, options: options.narrowed(to: key), name: title)
                                    }),
                                lookedAt: { noteInterest(StudyOptions(exerciseKeys: [$0])) }) { updated in
                        if keepsEdits { searchEdits[id] = updated } else { save(updated, for: id.study) }
                    }
                    .navigationTransition(.zoom(sourceID: id, in: zoom))
                    .onAppear {
                        openCards[id] = card
                        noteInterest(options)
                        pageAppeared(Self.tileKey(id))
                    }
                    .onDisappear { pageDisappeared(Self.tileKey(id)) }
                }
            }
        }
    }

    /// A chart kept off the gallery that a Data home card opens, such as Weight Moved.
    private func homeCard(_ id: GalleryCardID) -> GalleryCard? {
        guard id.favorite == nil, !id.isAnswer, id.exerciseKeys.isEmpty else { return nil }
        return ChartSearch.card(for: id.study, history: history, saved: SavedStudyViews(data: storedOptions),
                                interest: ChartInterest(data: storedInterest), rank: liftRank, cache: cache)
    }

    /// Shows the charts for the text once typing pauses.
    private func apply(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != appliedQuery else { return }
        searchEdits.removeAll()
        plan = nil
        showsAllCharts = false
        appliedQuery = text
    }

    /// Runs a search chosen from a row, a chip or "Did you mean", and keeps it in the recent searches.
    private func run(_ text: String) {
        query = text
        apply(text)
        record()
        searchFocused = false
    }

    private func record() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != lastRecorded else { return }
        journal.record(text)
        lastRecorded = text
        let read = ChartQuery(text, history: history)
        noteInterest(StudyOptions(muscles: read.muscles, exerciseKeys: read.exerciseKeys))
    }

    private func toggleFavorite(_ study: TrainingStudy, options: StudyOptions, name: String) {
        if let data = try? FavoriteCharts(data: storedFavorites).toggling(study, options: options, name: name) {
            storedFavorites = data
        }
        noteInterest(options)
    }

    /// Local results are already on screen. A question can add the model's chart picks a moment later.
    private func askModel(_ input: String) async {
        guard model.isAvailable, ChartSearch.asksModel(ChartQuery(input, history: history)) else { return }
        // A saved plan applies at once. A new one waits for a longer pause, so half-typed questions don't use the model.
        if journal.cachedPlan(input) == nil {
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
        }
        let suggestions = results.cards.prefix(4).map(\.id.study)
        let resolved = await journal.resolve(input) {
            try await model.plan(for: input, suggestions: suggestions)
        }
        // Don't reorder charts under someone who has opened or edited one.
        guard !Task.isCancelled, path.isEmpty, searchEdits.isEmpty else { return }
        plan = resolved
    }

    /// The chart gallery: favorites, then every chart, or a search's charts.
    /// Below the home cards, a heading sets the tiles apart from the cards above.
    @ViewBuilder private func charts(_ layout: GalleryLayout, favorites: [GalleryCard], searching: Bool,
                                     belowHome: Bool = false) -> some View {
        let shown = layout.shown
        let empty = layout.empty
        // Saved graphs show only on the gallery. A starred one shows under Favorites instead of with the rest.
        let graphs = searching ? [] : CustomGraphStore.saved(storedGraphs)
        let favoriteGraphs = graphs.filter(\.isFavorite)
        let hasFavorites = !favorites.isEmpty || !favoriteGraphs.isEmpty
        if searching { reading }
        // While rearranging, an empty Favorites section stays open as a place to drop charts.
        let showsFavorites = hasFavorites || (rearranging && !searching)
        if belowHome, !showsFavorites, !shown.isEmpty {
            Text("Charts").font(.title3.bold()).padding(.top, 8).accessibilityAddTraits(.isHeader)
        }
        if showsFavorites {
            Text("Favorites").font(.title3.bold()).padding(.top, belowHome ? 8 : 0).accessibilityAddTraits(.isHeader)
            let tiles = favorites.map(ChartTile.card) + favoriteGraphs.map(ChartTile.saved)
            let order = arranged(tiles.map(\.key), in: .favorites)
            let byKey = Dictionary(tiles.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            if tiles.isEmpty {
                FavoritesDropArea(targeted: emptyFavoritesTargeted)
                    .onTileDrop(accepts: { accepts(in: .favorites) }, isTargeted: $emptyFavoritesTargeted) {
                        drop(in: .favorites, at: 0)
                    }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(Array(order.enumerated()), id: \.element) { index, key in
                        if let item = byKey[key] {
                            chartTile(item, fixedName: false)
                                .rearrangeable(rearrangeTile(key, item: item, at: index, in: .favorites, order: order))
                        }
                    }
                }
                .onTileDrop(accepts: { accepts(in: .favorites) }) { drop(in: .favorites, at: order.count) }
            }
            if !layout.shown.isEmpty {
                Text("All charts").font(.title3.bold()).padding(.top, 8).accessibilityAddTraits(.isHeader)
            }
        }
        if let answer = results.answer {
            tile(answer, expanded: true, fixedName: false)
        }
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            if searching {
                // A search keeps its own ranking, with the Custom Graph tile last.
                ForEach(shown) { tile($0, expanded: false, fixedName: false) }
                if !shown.isEmpty { CustomGraphTile() }
            } else {
                // Every chart, saved graph and the Custom Graph tile, most used first.
                let tiles = chartTiles(shown, graphs: graphs.filter { !$0.isFavorite })
                let order = arranged(tiles.map(\.key), in: .charts)
                let byKey = Dictionary(tiles.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
                ForEach(Array(order.enumerated()), id: \.element) { index, key in
                    if let item = byKey[key] {
                        chartTile(item, fixedName: true)
                            .rearrangeable(rearrangeTile(key, item: item, at: index, in: .charts, order: order))
                    }
                }
            }
        }
        .onTileDrop(accepts: { !searching && accepts(in: .charts) }) {
            drop(in: .charts, at: arranged(chartTiles(shown, graphs: graphs.filter { !$0.isFavorite }).map(\.key),
                                           in: .charts).count)
        }
        if shown.count < layout.filledCount {
            Button("All \(layout.filledCount) charts for \(scopeName)") { showsAllCharts = true }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("data.search.all")
        }
        if !empty.isEmpty {
            DisclosureGroup("\(empty.count) \(empty.count == 1 ? "chart has" : "charts have") no data for this search") {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(empty) { tile($0, expanded: false, fixedName: false) }
                }
                .padding(.top, 12)
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .accessibilityIdentifier("data.search.empty")
        }
    }

    /// One gallery tile.
    private enum ChartTile {
        case card(GalleryCard)
        case saved(SavedGraph)
        case customGraph

        var key: String {
            switch self {
            case .card(let card): StudyGallery.tileKey(card.id)
            case .saved(let saved): GalleryTileKey.savedGraph(saved.id)
            case .customGraph: GalleryTileKey.customGraph
            }
        }

        /// Whether the tile can move into Favorites: built-in charts and saved graphs, not the Custom Graph tile.
        var canBeFavorite: Bool {
            if case .customGraph = self { false } else { true }
        }
    }

    /// The charts, then saved graphs, then the Custom Graph tile: the order before any use or pins.
    private func chartTiles(_ shown: [GalleryCard], graphs: [SavedGraph]) -> [ChartTile] {
        shown.map(ChartTile.card) + graphs.map(ChartTile.saved) + (shown.isEmpty ? [] : [.customGraph])
    }

    @ViewBuilder private func chartTile(_ item: ChartTile, fixedName: Bool) -> some View {
        switch item {
        case .card(let card):
            tile(card, expanded: false, fixedName: fixedName)
        case .saved(let saved):
            savedTile(saved)
        case .customGraph:
            CustomGraphTile()
        }
    }

    static func tileKey(_ id: GalleryCardID) -> String {
        id.favorite.map(GalleryTileKey.favorite) ?? GalleryTileKey.chart(id.study)
    }

    // MARK: Order and rearranging

    private func arranged(_ keys: [String], in section: GallerySection) -> [String] {
        ChartOrder.arranged(keys, scores: usageScores, pins: ChartPins(data: storedPins)[section])
    }

    private func rearrangeTile(_ key: String, item: ChartTile, at index: Int, in section: GallerySection,
                               order: [String]) -> RearrangeTile {
        RearrangeTile(
            key: key, editing: rearranging, tiltsLeft: index.isMultiple(of: 2),
            isDragged: dragMoving && dragged?.key == key, isDropTarget: dropTarget == key,
            lift: {
                pinsBeforeDrag = ChartPins(data: storedPins)
                dragged = (key, section, item)
                dragMoving = false
            },
            accepts: { accepts(in: section) },
            hover: {
                guard let dragged else { return }
                // The first hover is over the lifted tile itself: the drag is under way, so the gallery jiggles.
                if !dragMoving {
                    dragMoving = true
                    withAnimation { rearranging = true }
                }
                guard dragged.key != key, let slot = order.firstIndex(of: key) else { return }
                if dragged.section == section {
                    withAnimation(.snappy) { storedPins = pinsBeforeDrag.pinning(dragged.key, at: slot, in: section).encoded }
                } else {
                    // Back in its own section, the tile returns to where the drag began.
                    withAnimation(.snappy) { storedPins = pinsBeforeDrag.encoded }
                    dropTarget = key
                }
            },
            leave: { if dropTarget == key { dropTarget = nil } },
            drop: { drop(in: section, at: order.firstIndex(of: key) ?? order.count) },
            open: { opened(key) })
    }

    /// Whether the tile being dragged may land in `section`. The Custom Graph tile can't be a favorite.
    private func accepts(in section: GallerySection) -> Bool {
        guard let dragged else { return false }
        return dragged.section == section || dragged.item.canBeFavorite
    }

    /// Ends the drag. A tile from the other section moves here: into Favorites it becomes a favorite, out of
    /// Favorites it stops being one. Either way it is pinned at `slot`.
    private func drop(in section: GallerySection, at slot: Int) {
        defer { endDrag() }
        guard let dragged, dragged.section != section else { return }
        let favorites = FavoriteCharts(data: storedFavorites)
        switch (dragged.item, section) {
        case (.saved(let saved), _):
            // A saved graph keeps its key in both sections. Only its star changes.
            withAnimation(.snappy) {
                CustomGraphStore.toggleFavorite(saved.id, in: &storedGraphs)
                storedPins = pinsBeforeDrag.moving(dragged.key, from: dragged.section, to: dragged.key,
                                                   at: slot, in: section).encoded
            }
        case (.card(let card), .favorites):
            let display = card.result.presented(as: card.options.presentation, transpose: card.options.transpose)
            guard let added = try? favorites.adding(card.id.study, options: card.options, name: display.displayTitle)
            else { return }
            withAnimation(.snappy) {
                storedFavorites = added.data
                storedPins = pinsBeforeDrag.moving(dragged.key, from: .charts, to: GalleryTileKey.favorite(added.id),
                                                   at: slot, in: .favorites).encoded
            }
            noteInterest(card.options)
        case (.card(let card), .charts):
            guard let favorite = card.id.favorite, let data = try? favorites.removing(favorite) else { return }
            withAnimation(.snappy) {
                storedFavorites = data
                storedPins = pinsBeforeDrag.moving(dragged.key, from: .favorites, to: GalleryTileKey.chart(card.id.study),
                                                   at: slot, in: .charts).encoded
            }
        case (.customGraph, _):
            break
        }
    }

    private func endDrag() {
        dragged = nil
        dragMoving = false
        dropTarget = nil
    }

    private func endRearranging() {
        endDrag()
        guard rearranging else { return }
        withAnimation { rearranging = false }
    }

    /// Takes in the use since the gallery last appeared, and drops pins of charts that are gone.
    private func refreshOrder() {
        let usage = ChartUsage(data: storedUsage).pruned()
        usageScores = usage.scores()
        if usage.encoded != storedUsage { storedUsage = usage.encoded }

        let graphs = CustomGraphStore.saved(storedGraphs)
        let saved = Set(graphs.map { GalleryTileKey.savedGraph($0.id) })
        let favorites = Set(FavoriteCharts(data: storedFavorites).charts.map { GalleryTileKey.favorite($0.id) })
            .union(graphs.filter(\.isFavorite).map { GalleryTileKey.savedGraph($0.id) })
        let pins = ChartPins(data: storedPins)
            .keeping(.favorites, where: favorites.contains)
            .keeping(.charts) { !GalleryTileKey.isSavedGraph($0) || saved.contains($0) }
        if pins != ChartPins(data: storedPins) { storedPins = pins.encoded }
    }

    // MARK: Use

    /// A tap on a gallery tile. Its page's time on screen counts toward the same tile.
    private func opened(_ key: String) {
        storedUsage = ChartUsage(data: storedUsage).tapping(key).encoded
        // The clock starts at the tap: the page can appear before or after the tap ends.
        viewing = (key, .now)
    }

    /// Back from a page above the chart, the look resumes.
    private func pageAppeared(_ key: String) {
        guard viewing?.key == key, viewing?.since == nil else { return }
        viewing?.since = .now
    }

    private func pageDisappeared(_ key: String) {
        guard let viewing, viewing.key == key else { return }
        if let since = viewing.since {
            storedUsage = ChartUsage(data: storedUsage).viewing(key, seconds: Date.now.timeIntervalSince(since)).encoded
        }
        // Back on the gallery, the look is over. Otherwise a page above it is on screen, and coming back resumes it.
        self.viewing = path.isEmpty ? nil : (key, nil)
    }

    private var scopeName: String {
        results.scope.isEmpty ? "this search" : results.scope.map(\.label).joined(separator: " · ")
    }

    /// What the search read, why nothing matched, and what to try instead.
    @ViewBuilder private var reading: some View {
        if let correction {
            SpellingCorrectionNote(correction: correction)
        }
        if !results.scope.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(results.scope) { chip in
                        Menu {
                            ForEach(chip.alternatives, id: \.self) { choice in
                                Button(choice.name) { run(choice.text) }
                            }
                            if !chip.alternatives.isEmpty { Divider() }
                            Button("Remove", systemImage: "xmark", role: .destructive) { run(chip.removed) }
                        } label: {
                            Text(chip.label).font(.subheadline).lineLimit(1)
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Search reads \(chip.label)")
                        .accessibilityHint(chip.isLift ? "Choose another lift or remove it from the search." : "Remove it from the search.")
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("data.search.scope")
        }
        if let note = results.note {
            Label(note, systemImage: "info.circle")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("data.search.note")
        }
        if let suggestion = results.suggestion {
            Button { run(suggestion.text) } label: {
                Label("Did you mean \(suggestion.name)?", systemImage: "arrow.up.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityHint("Searches for \(suggestion.text).")
            .accessibilityIdentifier("data.search.suggestion")
        }
    }

    private func savedTile(_ saved: SavedGraph) -> some View {
        SavedGraphTile(saved: saved, history: history, rearranging: rearranging, unfavorite: {
            CustomGraphStore.toggleFavorite(saved.id, in: &storedGraphs)
        }, delete: {
            storedGraphs = CustomGraphStore.encode(CustomGraphStore.saved(storedGraphs).filter { $0.id != saved.id })
        })
    }

    /// A tile in the gallery shows the chart's fixed name. Searches and favorites name what they show.
    private func tile(_ card: GalleryCard, expanded: Bool, fixedName: Bool) -> some View {
        let options = searchEdits[card.id] ?? card.options
        let study = searchEdits[card.id] == nil ? card.result
            : cache.result(for: card.id.study, options: options, in: history, rank: liftRank)
        let display = study.presented(as: options.presentation, transpose: options.transpose)
        return NavigationLink(value: card.id) {
          Group {
            if card.id.study == .workouts, !expanded, study.figure != nil {
                WorkoutTimeTile(calendar: TrainingCalendar(history: history))
            } else {
            // Title, what it's about, one big number, then a clean mini chart.
            VStack(alignment: .leading, spacing: 4) {
                Text(study.galleryName(fixed: fixedName))
                    .font(expanded ? .headline : .subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let subject = study.subject, study.figure != nil {
                    Text(subject).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let headline = study.headline, study.figure != nil {
                    Text(headline)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if study.figure != nil {
                    StudyThumbnail(study: display.miniChart)
                        .aspectRatio(expanded ? 2.4 : 1.7, contentMode: .fit)
                        .padding(.top, 4)
                } else {
                    Text(study.emptyReason).font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if expanded {
                    Text(study.summary).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            }
          }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .powerJackGroupedCard()
            .matchedTransitionSource(id: card.id, in: zoom)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            // While rearranging, holding a tile picks it up instead of opening its menu.
            if let favorite = card.id.favorite, !rearranging {
                Button("Remove from Favorites", systemImage: "star.slash", role: .destructive) {
                    if let data = try? FavoriteCharts(data: storedFavorites).removing(favorite) { storedFavorites = data }
                }
            }
        }
        .accessibilityLabel(study.galleryAccessibilityName(fixed: fixedName) + (expanded ? ". " + study.summary : ""))
        .accessibilityHint(study.figure == nil ? "No matching history. Opens chart details." : "Opens full-size chart.")
        .accessibilityIdentifier(card.id.favorite != nil ? "data.favorite.\(study.id.rawValue)"
                                 : expanded ? "data.answer" : "data.study.\(study.id.rawValue)")
    }
}

/// What an empty search offers, laid out like Maps: quick chips, the lifter's recent searches and a few to try.
struct DataSearchStart: View {
    let recent: [String]
    let ideas: [SearchIdea]
    let chips: [SearchIdea]
    let run: (String) -> Void
    let remove: (String) -> Void
    let clear: () -> Void

    /// Recents kept on hand, and how many show before the lifter opens the rest.
    static let recentLimit = 12
    private static let shownRecents = 4
    @State private var showsAllRecents = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            chipRow
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        recentsTitle
                        Spacer()
                        Button("Clear", action: clear).font(.subheadline)
                    }
                    .padding(.horizontal, 4)
                    card(rows: showsAllRecents ? recent : Array(recent.prefix(Self.shownRecents))) { text in
                        recentRow(text)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Suggested").font(.title3.bold()).padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                card(rows: ideas) { idea in
                    row(idea.text, detail: idea.detail, symbol: idea.symbol)
                }
            }
        }
    }

    /// "Recents", with a chevron that opens the rest when there are more than fit.
    @ViewBuilder private var recentsTitle: some View {
        if recent.count > Self.shownRecents {
            Button {
                withAnimation(.snappy) { showsAllRecents.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text("Recents")
                    Image(systemName: "chevron.right")
                        .font(.headline).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showsAllRecents ? 90 : 0))
                }
                .font(.title3.bold())
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Recents")
            .accessibilityValue(showsAllRecents ? "All shown" : "\(Self.shownRecents) of \(recent.count) shown")
            .accessibilityHint(showsAllRecents ? "Shows fewer recent searches." : "Shows all recent searches.")
            .accessibilityAddTraits(.isHeader)
        } else {
            Text("Recents").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.self) { chip in
                    Button { run(chip.text) } label: {
                        Label(chip.text, systemImage: chip.symbol).font(.subheadline).lineLimit(1)
                    }
                    .buttonStyle(.glass)
                    .accessibilityHint("Searches \(chip.detail.lowercased()).")
                }
            }
            .padding(.vertical, 2)
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.horizontal, -16)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("data.search.chips")
    }

    /// Rows in one rounded card, with separators that start at the text.
    private func card<Row: Hashable>(rows: [Row], @ViewBuilder content: @escaping (Row) -> some View) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                if index > 0 { Divider().padding(.leading, 58) }
                content(row)
            }
        }
        .powerJackGroupedCard()
    }

    /// A recent search: a plain magnifying glass, and a trailing ••• menu (also on long-press) to remove it.
    private func recentRow(_ text: String) -> some View {
        HStack(spacing: 0) {
            row(text, symbol: "magnifyingglass", circled: false)
            Menu {
                removeButton(text)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .tint(.secondary)
            .padding(.trailing, 4)
            .accessibilityLabel("More for \(text)")
        }
        .contextMenu { removeButton(text) }
    }

    private func removeButton(_ text: String) -> some View {
        Button("Remove from Recents", systemImage: "trash", role: .destructive) { remove(text) }
    }

    /// A row that runs its search. Suggested rows set their symbol in a small circle; recents keep it plain.
    private func row(_ text: String, detail: String? = nil, symbol: String, circled: Bool = true) -> some View {
        Button { run(text) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(circled ? .subheadline.weight(.semibold) : .body)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(circled ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text).foregroundStyle(.primary).lineLimit(1)
                    if let detail {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: detail == nil ? 50 : 58)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Searches for it.")
    }
}

/// Rasterize only the visible tiles, at the device scale and in its current appearance.
private struct StudyThumbnail: View {
    let study: StudyResult
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @State private var image: Image?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Group {
                if let image { image.resizable() } else { StudyFigureView(study: study, compact: true) }
            }
            .frame(width: size.width, height: size.height)
            .onChange(of: ThumbnailInput(size: size, scheme: scheme, scale: scale, study: study), initial: true) {
                guard size.width > 0, size.height > 0 else { return }
                let content = StudyFigureView(study: study, compact: true)
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: content)
                renderer.scale = scale
                image = renderer.cgImage.map { Image(decorative: $0, scale: scale) }
            }
        }
        .accessibilityHidden(true)
    }

    private struct ThumbnailInput: Equatable {
        var size: CGSize
        var scheme: ColorScheme
        var scale: CGFloat
        var study: StudyResult
    }
}

private struct StudyDetail: View {
    let study: StudyResult
    let history: StudyHistory
    let options: StudyOptions
    let saveSearchView: (() -> Void)?
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    let graphFavorites: GraphFavorites
    /// One lift's graph was opened on its own, which moves it up the page next time.
    let lookedAt: (String) -> Void
    let apply: (StudyOptions) -> Void
    @State private var customizing = false
    @State private var choosingExercises = false
    @State private var expanded: ExpandedGraph?
    /// Workouts shows time spent training rather than its generic bars, unless it answers a search question.
    private var showsTime: Bool { study.id == .workouts && study.question == nil && study.figure != nil }
    @Environment(\.colorScheme) private var scheme
    /// Charts grow with the reader's text size so axis labels never crowd.
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 290

    var body: some View {
        ChartPage(range: study.question == nil ? range : nil, ranges: study.id.ranges) {
            if showsTime {
                Text(study.id.caption).font(.largeTitle.bold())
                TimeHeader(calendar: TrainingCalendar(history: history), range: range.wrappedValue)
            } else {
                Text(study.displayTitle).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                Text(study.scope).font(.subheadline).foregroundStyle(.secondary)
            }
            if showsTime {
                // The time header says it all.
            } else if study.question == nil {
                Text(study.explanation).font(.body)
            } else if !study.summary.isEmpty {
                Text(study.summary).font(.body)
            }
            if let lifted { TotalLiftedHeader(totals: lifted.totals, unit: history.unit) }
        } content: {
            // Weight Moved leads with its muscle pie, then titles the weekly bars to match.
            if let byMuscle = lifted?.byMuscle {
                StudyPiesView(pies: [byMuscle], note: nil, compact: false)
                Text("Weight over time").font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.top, 10)
            }
            if showsTime {
                TimePageContent(calendar: TrainingCalendar(history: history),
                                history: history.configured(for: options, study: study.id), range: range.wrappedValue)
            } else if study.question == nil && study.figure == nil && !waitingGraphs.isEmpty {
                // Only picked exercises without sets: their notes stand in for the empty chart.
            } else if study.question == nil || study.figure != nil {
                chart
            }
            if picksExercises {
                ForEach(waitingGraphs, id: \.self, content: waitingGraph)
                exercisesButton
            }
        } actions: {
            Button(isFavorite ? "Remove from Favorites" : "Add to Favorites",
                   systemImage: isFavorite ? "star.fill" : "star", action: toggleFavorite)
                .accessibilityIdentifier("data.detail.favorite")
            if let saveSearchView {
                Button("Save as Default View", systemImage: "pin", action: saveSearchView)
            }
            if study.question == nil {
                ChartCustomizeButton { customizing = true }
            }
        }
        // The tab bar stays: hiding it here could leave it hidden after going back to the gallery.
        .navigationTitle("Chart").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $customizing) {
            StudyCustomizationView(id: study.id, history: history, apply: apply, draft: options)
        }
        .sheet(isPresented: $choosingExercises) {
            GraphExercisesSheet(charted: history.strengthChoices(), shown: shownExercises,
                                emptyInRange: Set(shownExercises).subtracting(study.graphKeys)) { keys in
                var updated = options
                updated.exerciseKeys = keys
                // The picked exercises replace a muscle focus, so the page shows exactly what's ticked.
                updated.muscles = []
                apply(updated)
            }
            .presentationDetents([.medium, .large])
        }
        .navigationDestination(for: RepRangeRow.Link.self) { link in
            switch link {
            case .muscle(let muscle):
                RepRangeMusclePage(muscle: muscle, history: history.configured(for: options, study: study.id))
            case .group(let name):
                RepRangeMusclePage(name: name, muscles: StudyHistory.mainMuscles.first { $0.name == name }?.muscles ?? [],
                                   history: history.configured(for: options, study: study.id))
            case .lift:
                EmptyView()
            }
        }
        .fullScreenCover(item: $expanded) { graph in
            // A lift opened from a page of several graphs keeps its own star in the header.
            StudyFullscreenView(study: graph.study, title: graph.title,
                                graphFavorites: study.graphKeys.count > 1 ? graphFavorites : nil)
        }
        .accessibilityIdentifier("data.detail.\(study.id.rawValue)")
    }

    /// This chart's own saved range, apart from the range the muscle and lift pages share.
    private var range: Binding<ChartRange> {
        Binding(get: { options.range(for: study.id) },
                set: { var updated = options; updated.setRange($0, for: study.id); apply(updated) })
    }

    @ViewBuilder private var chart: some View {
        let view = StudyFigureView(study: study, compact: false) { panel, title in
            expanded = ExpandedGraph(study: panel, title: title)
            if let key = panel.graphKeys.first { lookedAt(key) }
        }
        .environment(\.graphFavorites, graphFavorites)
        if hasSingleFigure {
            HStack {
                Spacer()
                ExpandChartButton(title: study.displayTitle) {
                    expanded = ExpandedGraph(study: study, title: study.displayTitle)
                }
            }
            .padding(.bottom, -16)
        }
        switch study.figure {
        case .traces(let series, _):
            view.frame(height: chartHeight)
            legend(series.map(\.name))
        case .bars where study.usesRepRangeBars:
            // Carries its own legend and row heights.
            view
        case .bars(let bars):
            if study.horizontalCategories {
                // Every row keeps its height. Past twelve the chart scrolls inside the card.
                let rows = bars.map(\.label).studyUnique
                let row = StudyCategoryPlot.rowHeight(labels: rows)
                if rows.count > StudyCategoryPlot.visibleRows {
                    ScrollView { view.frame(height: StudyCategoryPlot.height(labels: rows)) }
                        .frame(height: CGFloat(StudyCategoryPlot.visibleRows) * row + 44)
                } else {
                    view.frame(height: StudyCategoryPlot.height(labels: rows))
                }
            } else {
                view.frame(height: chartHeight - 20)
            }
            let labels = bars.reduce(into: [String]()) {
                if !$1.group.isEmpty && !$0.contains($1.group) { $0.append($1.group) }
            }
            if !labels.isEmpty { legend(labels) }
        case .comparison(let points, _):
            view.frame(height: max(160, CGFloat(Set(points.map(\.category)).count) * 54))
            legend(points.map(\.series).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
        case .matrix:
            view
        case .liftPanels, .attempts, .table, .pies, nil: view
        }
    }

    private func legend(_ labels: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                HStack(spacing: 6) {
                    Circle().fill(ChartPalette.color(at: i, scheme: scheme)).frame(width: 8, height: 8)
                    Text(label).font(.caption)
                }
            }
        }
    }

    @Query private var exercises: [Exercise]

    /// Picked exercises with no graph yet: nothing logged, or nothing in the chosen range.
    private var waitingGraphs: [String] {
        guard picksExercises else { return [] }
        return options.exerciseKeys.filter { !study.graphKeys.contains($0) }
    }

    /// Where a picked exercise's graph will go, with why it's empty.
    private func waitingGraph(_ key: String) -> some View {
        let logged = history.sessions.contains { $0.key == key && !$0.done.isEmpty }
        let name = exercises.first { $0.searchKey == key }?.exerciseName ?? history.exerciseName(for: key)
        return VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.headline)
            Text(logged ? "No sets in this range. Pick a longer range to see its graph."
                        : "Your graph appears here after you log this exercise.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .powerJackGroupedCard()
        .accessibilityElement(children: .combine)
    }

    /// Estimated 1RM shows a graph per exercise, and the lifter picks which.
    private var picksExercises: Bool { study.id == .strength && study.question == nil }

    /// The exercises on the page: the picked ones, even those with nothing in the range, or the graphs shown.
    private var shownExercises: [String] {
        study.graphKeys + options.exerciseKeys.filter { !study.graphKeys.contains($0) }
    }

    private var exercisesButton: some View {
        VStack(spacing: 6) {
            Button { choosingExercises = true } label: {
                Label("Add or Remove Exercises", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("data.graphs.edit")
            Text("Exercises you open most come first.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    /// Each graph opens on its own: one lift panel, or the study's single figure.
    private struct ExpandedGraph: Identifiable {
        let study: StudyResult
        let title: String
        var id: String { title }
    }

    /// Lift panels carry an expand control per lift. Every other figure has one for the whole graph.
    private var hasSingleFigure: Bool {
        switch study.figure {
        case .liftPanels, .pies, nil: false
        // Reps by Muscle's donut carries its own expand button.
        case .bars where study.usesRepRangeBars && study.repsPie != nil: false
        default: true
        }
    }

    /// Weight Moved's totals and their split by muscle.
    private var lifted: (totals: StudyHistory.LiftedTotals, byMuscle: StudyPie?)? {
        guard study.id == .totalLifted, study.question == nil else { return nil }
        let history = history.configured(for: options, study: .totalLifted)
        let totals = history.liftedTotals()
        return (totals, history.liftedByMuscle(totals.sessions))
    }
}

#if DEBUG && targetEnvironment(simulator)
#Preview("Data Gallery · Sample Training History") {
    let store = PowerJackStore(inMemory: true)
    let container = store.container!
    let seeded = Result { try SimulatorTrainingHistory.populate(in: container.mainContext) }

    switch seeded {
    case .success:
        ProgramDataView()
            .modelContainer(container)
    case .failure(let error):
        ContentUnavailableView {
            Label("Sample history unavailable", systemImage: "exclamationmark.triangle")
        } description: {
            Text(error.localizedDescription)
        }
    }
}
#endif

extension StudyResult {
    /// The gallery tile's chart: one lift's panel rather than a stack of them.
    var miniChart: StudyResult {
        var mini = self
        if case .liftPanels(let series) = figure, let first = series.first { mini.figure = .liftPanels([first]) }
        return mini
    }
}

/// Weight Moved's exact total for the chosen dates, its change, and the lifts behind it.
private struct TotalLiftedHeader: View {
    let totals: StudyHistory.LiftedTotals
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: unit.value(fromTenthsPounds: totals.total).formatted(.number.precision(.fractionLength(0))),
                          unit: unit.symbol)
                if let change = totals.change {
                    Group {
                        if change == 0 {
                            Text("— flat vs the span before").foregroundStyle(.secondary)
                        } else if change > 0 {
                            Text("▲ \(change)% vs the span before").foregroundStyle(.green)
                        } else {
                            Text("▼ \(-change)% vs the span before").foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
            .accessibilityElement(children: .combine)
            let top = totals.topLifts
            if !top.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("TOP LIFTS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.bottom, 6)
                    ForEach(Array(top.enumerated()), id: \.offset) { index, lift in
                        if index > 0 { Divider() }
                        HStack {
                            Text(lift.name).lineLimit(2)
                            Spacer()
                            Text(lift.share.formatted(.percent.precision(.fractionLength(0))))
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.subheadline)
                        .frame(minHeight: 36)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(16)
                .powerJackGroupedCard()
            }
        }
    }
}
