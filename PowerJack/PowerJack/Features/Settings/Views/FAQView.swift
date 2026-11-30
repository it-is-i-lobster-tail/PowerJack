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
    @State private var result: (query: String, questions: Set<String>)?
    @State private var expandedQuestion: String?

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
                    ForEach(FAQ.topics, id: \.title) { topic in
                        let entries = topic.entries.filter { searchText.isEmpty || result?.questions.contains($0.question) == true }
                        if !entries.isEmpty {
                            FAQSection(topic: topic, entries: entries, expandedQuestion: $expandedQuestion)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search FAQ")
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

#Preview("FAQ") {
    NavigationStack {
        FAQView()
    }
}
