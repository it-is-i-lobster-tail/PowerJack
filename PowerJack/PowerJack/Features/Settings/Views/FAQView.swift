//
//  FAQView.swift
//  PowerJack
//

import SwiftUI

// Questions grouped by topic. Tapping a question opens its answer below it.
// A ScrollView rather than a List: a List cell jumps to its new height and re-centers
// the question, so the question can't stay put while the answer opens.
struct FAQView: View {
    @State private var query = ""
    /// The search and its matching questions, best first.
    @State private var result: (query: String, questions: [String])?
    @State private var expandedQuestion: String?
    @State private var position = ScrollPosition()

    /// Opens with `question`'s answer showing and scrolled to, as from a Settings search.
    init(opening question: String? = nil) {
        _expandedQuestion = State(initialValue: question)
    }

    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        content.traceScreen("FAQ")
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                if !searchText.isEmpty && result?.query != searchText {
                    ProgressView("Searching FAQ…").frame(maxWidth: .infinity)
                } else if !searchText.isEmpty && result?.questions.isEmpty == true {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ForEach(shownTopics, id: \.topic.title) { shown in
                        FAQSection(topic: shown.topic, entries: shown.entries, expandedQuestion: $expandedQuestion)
                    }
                }
            }
            .padding()
        }
        .scrollPosition($position)
        .onAppear {
            if let expandedQuestion { position.scrollTo(id: expandedQuestion, anchor: .top) }
        }
        .background(Color(.systemGroupedBackground))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search FAQ")
        .searchAutocorrects()
        .onChange(of: query) { expandedQuestion = nil }
        .task(id: searchText) {
            let text = searchText
            guard !text.isEmpty else { result = nil; return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            let questions = await FAQSearch.shared.questions(for: text)
            guard !Task.isCancelled else { return }
            result = (text, questions)
        }
        .navigationTitle("FAQ")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Every topic while not searching. While searching, only the matching questions, best first,
    /// still under their topics: the topic with the best match comes first.
    private var shownTopics: [(topic: FAQ.Topic, entries: [FAQ.Entry])] {
        guard !searchText.isEmpty, let questions = result?.questions else {
            return FAQ.topics.map { (topic: $0, entries: $0.entries) }
        }
        let rank = Dictionary(questions.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        func position(_ entry: FAQ.Entry) -> Int { rank[entry.question, default: .max] }
        return FAQ.topics
            .map { topic in (topic: topic, entries: topic.entries.filter { rank[$0.question] != nil }.sorted { position($0) < position($1) }) }
            .filter { !$0.entries.isEmpty }
            .sorted { position($0.entries[0]) < position($1.entries[0]) }
    }
}

private struct FAQSection: View {
    let topic: FAQ.Topic
    let entries: [FAQ.Entry]
    @Binding var expandedQuestion: String?

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            Text(topic.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(entries, id: \.question) { entry in
                    if entry != entries.first {
                        Divider().padding(.leading)
                    }
                    FAQRow(entry: entry, expandedQuestion: $expandedQuestion)
                        .id(entry.question)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: LayoutMetrics.curvedCornerRaius))
        }
    }
}

private struct FAQRow: View {
    let entry: FAQ.Entry

    @Binding var expandedQuestion: String?
    private var isExpanded: Bool { expandedQuestion == entry.question }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.45)) {
                    expandedQuestion = isExpanded ? nil : entry.question
                }
            } label: {
                HStack {
                    Text(entry.question)
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding()
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides the answer" : "Shows the answer")

            if isExpanded {
                FAQAnswer(entry: entry)
                    .padding([.horizontal, .bottom])
            }
        }
    }
}

private struct FAQAnswer: View {
    let entry: FAQ.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            ForEach(entry.answer, id: \.self) { part in
                switch part {
                case .text(let paragraph):
                    Text(paragraph)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                case .figure(let figure):
                    FAQFigure(figure: figure)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, LayoutMetrics.compactSpacing)
                case .screenshot(let screenshot):
                    FAQScreenshot(screenshot: screenshot)
                        .padding(.vertical, LayoutMetrics.compactSpacing)
                }
            }

            if !entry.sources.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sources")
                        .font(.footnote.weight(.semibold))
                    ForEach(entry.sources, id: \.self) { source in
                        Link(destination: source.url) {
                            Text(source.title)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.footnote)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A cropped screen with the control circled, at its natural size up to the answer's width.
private struct FAQScreenshot: View {
    let screenshot: FAQ.Screenshot

    var body: some View {
        Image(screenshot.image)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: LayoutMetrics.cardCornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: LayoutMetrics.cardCornerRadius)
                    .strokeBorder(.separator)
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(screenshot.description)
    }
}

#Preview("FAQ") {
    NavigationStack {
        FAQView()
    }
}
