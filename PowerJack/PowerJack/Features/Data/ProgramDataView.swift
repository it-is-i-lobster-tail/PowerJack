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
    @State private var storyEdit: GraphConfig?
    @State private var scrollPosition = ScrollPosition()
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
                        charts(layout, favorites: favorites, searching: false, home: summary)
                    } else {
                        charts(layout, favorites: favorites, searching: searching, searchExercises: summary.exercises)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
            }
            .scrollPosition($scrollPosition)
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
                }
            }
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
                                               calendar: history.calendar,
                                               seconds: history.setSeconds(forExercise: key)), unit: history.unit)
                        .onAppear { noteInterest(StudyOptions(exerciseKeys: [key])) }
                case .muscle(let muscle):
                    MusclePage(muscle: muscle, sessions: history.sessions, today: history.today, calendar: history.calendar)
                case .workoutWeek:
                    if let workouts = summary.workouts {
                        WorkoutWeekPage(workouts: workouts, unit: history.unit)
                    }
                case .records:
                    RecordsPage(records: summary.records, unit: history.unit, today: history.today, calendar: history.calendar)
                case .exercises(let filter):
                    ExercisesPage(exercises: filter.map { summary.exercises.filter($0.matches) } ?? summary.exercises, recordKeys: summary.recordKeys, unit: history.unit,
                                  today: history.today, calendar: history.calendar, scopeName: filter?.name)
                case .customGraph(let id):
                    CustomGraphPage(history: history, savedID: id)
                }
            }
            .navigationDestination(for: GraphConfig.self) { config in
                CustomGraphPage(history: history, savedID: nil, searchDraft: config)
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
                    Group {
                        if let name = card.weightMovedMuscle,
                           let slice = history.weightMovedSlice(for: name, options: options) {
                            slice.page
                        } else {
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
                        }
                    }
                    .navigationTransition(.zoom(sourceID: id, in: zoom))
                    .onAppear {
                        openCards[id] = card
                        noteInterest(options)
                    }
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
        storyEdit = nil
        searchEdits.removeAll()
        plan = nil
        showsAllCharts = false
        appliedQuery = text
        scrollPosition.scrollTo(edge: .top)
    }

    /// Runs a search chosen from a row, a chip or "Did you mean", and keeps it in the recent searches.
    private func run(_ text: String) {
        query = text
        apply(text)
        record()
        searchFocused = false
        scrollPosition.scrollTo(edge: .top)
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
    /// `home` is the Data home's summary when the charts sit below it, which adds the Exercises tile.
    @ViewBuilder private func charts(_ layout: GalleryLayout, favorites: [GalleryCard], searching: Bool,
                                     home: DataSummary? = nil, searchExercises: [DataSummary.Lift] = []) -> some View {
        let belowHome = home != nil
        let shown = layout.shown
        let empty = layout.empty
        // Saved graphs show only on the gallery. A starred one shows under Favorites instead of with the rest.
        let graphs = searching ? [] : CustomGraphStore.saved(storedGraphs)
        let favoriteGraphs = graphs.filter(\.isFavorite)
        let hasFavorites = !favorites.isEmpty || !favoriteGraphs.isEmpty
        let generated = searching ? results.generated : nil
        // Show one row of built-in charts before a generated plot that may be several screens tall.
        let leading = shown.prefix(generated == nil ? 0 : columns.count)
        let remaining = shown.dropFirst(leading.count)
        let standardNote = storyEdit == nil ? results.standardScopeNote
            : "Standard charts use the original search. Your edits apply to the custom graphs."
        if searching { reading }
        if belowHome, !hasFavorites, !shown.isEmpty {
            Text("Charts").font(.title3.bold()).padding(.top, 8).accessibilityAddTraits(.isHeader)
        }
        if hasFavorites {
            Text("Favorites").font(.title3.bold()).padding(.top, belowHome ? 8 : 0).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(favorites) { tile($0, expanded: false, fixedName: false) }
                ForEach(favoriteGraphs) { savedTile($0) }
            }
            if !layout.shown.isEmpty {
                Text("All charts").font(.title3.bold()).padding(.top, 8).accessibilityAddTraits(.isHeader)
            }
        }
        if storyEdit == nil, let answer = results.answer {
            tile(answer, expanded: true, fixedName: false)
        }
        if !leading.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Standard charts").font(.headline).accessibilityAddTraits(.isHeader)
                if let note = standardNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(leading) { tile($0, expanded: false, fixedName: false) }
            }
        }
        if let result = generated {
            SearchGraphStoryView(source: result, text: correction ?? appliedQuery, history: history, edit: $storyEdit) { config in
                searchFocused = false
                path.append(config)
            }
        }
        if searching && !remaining.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(leading.isEmpty ? "Standard charts" : "More standard charts").font(.headline).accessibilityAddTraits(.isHeader)
                if leading.isEmpty, let note = standardNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            if let home, !home.exercises.isEmpty {
                ExercisesTile(exercises: home.exercises, unit: history.unit)
            }
            ForEach(remaining) { card in
                tile(card, expanded: false, fixedName: !searching)
            }
            if searching, shown.contains(where: { $0.id.study == .strength }), let filter = results.exerciseFilter,
               case let lifts = searchExercises.filter(filter.matches), !lifts.isEmpty {
                ExercisesTile(exercises: lifts, unit: history.unit, filter: filter)
            }
            // Saved graphs, then the Custom Graph tile, always last.
            ForEach(graphs.filter { !$0.isFavorite }) { savedTile($0) }
            if !shown.isEmpty && generated == nil { CustomGraphTile() }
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
        SavedGraphTile(saved: saved, history: history, unfavorite: {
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
        let range = options.range(for: study.id)
        // Standard charts use preset ranges; their titles omit the default even for a dated search.
        let includesDates = study.subject?.components(separatedBy: " · ").contains(range.label) == true
        let defaultDates = !appliedQuery.isEmpty && !expanded && !includesDates && range == study.id.defaultRange ? range.label : nil
        let subtitle = [study.subject, defaultDates].compactMap { $0 }.joined(separator: " · ")
        return NavigationLink(value: card.id) {
          Group {
            if card.id.study == .workouts, appliedQuery.isEmpty, !expanded, study.figure != nil {
                WorkoutTimeTile(calendar: TrainingCalendar(history: history))
            } else {
            // Title, what it's about, one big number, then a clean mini chart.
            VStack(alignment: .leading, spacing: 4) {
                Text(study.galleryName(fixed: fixedName))
                    .font(expanded ? .headline : .subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty, study.figure != nil {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(appliedQuery.isEmpty ? 2 : nil)
                }
                if let headline = study.headline, study.figure != nil {
                    Text(headline)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if let pie = study.exerciseVolume, !pie.slices.isEmpty {
                    ExerciseVolumePreview(pie: pie, weeks: study.id == .weeklySets ? study.setVolumeWeeks : nil)
                } else if study.figure != nil {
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
            if let favorite = card.id.favorite {
                Button("Remove from Favorites", systemImage: "star.slash", role: .destructive) {
                    if let data = try? FavoriteCharts(data: storedFavorites).removing(favorite) { storedFavorites = data }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([study.galleryAccessibilityName(fixed: fixedName), defaultDates, expanded ? study.summary : nil]
            .compactMap { $0 }.joined(separator: ". "), isEnabled: study.exerciseVolume == nil)
        .accessibilityHint(study.figure == nil ? "No matching history. Opens chart details." : "Opens full-size chart.")
        .accessibilityIdentifier(card.id.favorite != nil ? "data.favorite.\(study.id.rawValue)"
                                 : expanded ? "data.answer" : "data.study.\(study.id.rawValue)")
    }
}

private struct ExerciseVolumePreview: View {
    let pie: StudyPie
    let weeks: Double?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(pie.slices.prefix(3)), id: \.self) { lift in
                VStack(alignment: .leading, spacing: 2) {
                    Text(lift.name).font(.caption.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    Text(value(for: lift)).font(.caption2).foregroundStyle(.secondary)
                    if weeks != nil {
                        GeometryReader { area in
                            Capsule().fill(lift.ink(scheme))
                                .frame(width: area.size.width * lift.value / (pie.slices.first?.value ?? 1))
                        }
                        .frame(height: 4)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func value(for lift: StudyPie.Slice) -> String {
        if let weeks { return "\((lift.value / weeks).studyNumber) sets/week" }
        return "\(lift.text) reps · \(StudyPie.percent(pie.share(lift)))"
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
            // Weight Moved leads with its muscle pie, then the same muscles piling up over the range.
            if let byMuscle = lifted?.byMuscle {
                StudyPiesView(pies: [byMuscle.pie], note: nil, compact: false) {
                    history.weightMovedSlice(opening: $0, options: options)
                }
                Text("Weight over time").font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.top, 10)
                WeightMovedChart(trend: byMuscle.trend, pie: byMuscle.pie)
            } else if showsTime {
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

    /// Weight Moved's totals, their split by muscle, and that split over time.
    private var lifted: (totals: StudyHistory.LiftedTotals, byMuscle: (pie: StudyPie, trend: WeightMovedTrend)?)? {
        guard study.id == .totalLifted, study.question == nil else { return nil }
        let history = history.configured(for: options, study: .totalLifted)
        let totals = history.liftedTotals()
        return (totals, history.liftedByMuscle(totals.sessions).map { ($0, history.liftedByMuscleTrend($0, totals)) })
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
