import SwiftUI

/// Keeps edits local to the current search. Each panel opens with the exact configuration on screen.
struct SearchGraphStoryView: View {
    let source: SearchGraph
    let text: String
    let history: StudyHistory
    @Binding var edit: GraphConfig?
    let open: (GraphConfig) -> Void

    @State private var story: SearchGraphStory?
    @State private var detail: SearchGraphStory.Panel?
    @State private var muscle: Muscle?
    @State private var editing = false

    private struct Input: Equatable {
        let text: String
        let revision: Int
        let original: GraphConfig
        let edit: GraphConfig?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(story?.secondary == nil ? "Custom graph" : "Custom graphs")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    editing.toggle()
                } label: {
                    Label(editing ? "Done" : "Edit interpretation", systemImage: editing ? "checkmark" : "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("data.search.interpretation")
            }
            if editing {
                SearchGraphControls(config: Binding(get: { edit ?? story?.primary.config ?? source.config },
                    set: { edit = $0 }), history: history)
                if edit != nil {
                    Button("Reset to search") { edit = nil }
                        .font(.subheadline).frame(minHeight: 44)
                }
            }
            if let story {
                panel(story.primary, id: "data.search.graph", showHeading: story.secondary != nil)
                if let secondary = story.secondary {
                    panel(secondary, id: "data.story.secondary", showHeading: true)
                }
                if let selected = muscle ?? story.defaultMuscle, story.muscles.count > 1 {
                    Menu {
                        Picker("Explore muscle", selection: Binding(
                            get: { muscle ?? story.defaultMuscle },
                            set: { muscle = $0; detail = story.detail(for: $0) }
                        )) {
                            ForEach(story.muscles) { option in
                                Text(option.rawValue.capitalized).tag(Optional(option))
                            }
                        }
                    } label: {
                        Label("Explore \(selected.rawValue.capitalized)", systemImage: "chevron.up.chevron.down")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("data.story.muscle")
                }
                if let detail {
                    panel(detail, id: "data.story.detail", showHeading: true)
                } else if let muscle, let lift = story.singleExercise(for: muscle) {
                    Text("\(lift) accounted for all the matching \(muscle.rawValue) work.")
                        .font(.subheadline)
                        .accessibilityIdentifier("data.story.singleExercise")
                }
            }
        }
        .onChange(of: Input(text: text, revision: history.revision, original: source.config, edit: edit), initial: true) {
            let primary: SearchGraph
            if let config = edit {
                let graph = CustomGraph(sets: GraphSet.sets(in: history), settings: config.settings,
                                        interval: config.interval(today: history.today, calendar: history.calendar),
                                        unit: history.unit, calendar: history.calendar, today: history.today)
                primary = SearchGraph(config: config, graph: graph)
            } else {
                primary = source
            }
            let next = SearchGraphStory(ChartQuery(text, history: history), primary: primary, history: history,
                                        preservePrimary: edit != nil)
            story = next
            muscle = next.defaultMuscle
            detail = next.detail(for: next.defaultMuscle)
        }
        .onChange(of: text) { editing = false }
    }

    @ViewBuilder private func panel(_ item: SearchGraphStory.Panel, id: String, showHeading: Bool) -> some View {
        if showHeading {
            Text(item.heading).font(.headline).padding(.top, 4).accessibilityAddTraits(.isHeader)
        }
        let config = item.config
        let filter = config.settings.filter
        let subjects = filter.exercises.map { history.exerciseName(for: $0) }.sorted()
            + filter.muscles.map { $0.rawValue.capitalized }.sorted()
        let scope = [config.spanName(today: history.today, calendar: history.calendar),
                     subjects.formatted(.list(type: .and)),
                     config.settings.setFilter?.description(unit: history.unit) ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        SearchGraphCard(result: SearchGraph(config: config, graph: item.graph), scope: scope, identifier: id) { open(config) }
    }
}
