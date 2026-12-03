import SwiftUI

/// The frame every chart page shares, so a change here reaches them all: a scrolling column with the
/// page's header, the segmented range bar, its content, and its toolbar buttons.
struct ChartPage<Header: View, Content: View, Actions: View>: View {
    /// Nil hides the range bar, such as on a search answer or a lift with no estimates.
    let range: Binding<ChartRange>?
    var ranges = ChartRange.allCases
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions
    @State private var emptyTaps = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let range { ChartRangePicker(range: range, choices: ranges, segmented: true) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .environment(\.chartPageEmptyTaps, emptyTaps)
        }
        // Buttons, bars and slices take their own taps. Anything else lets a chart drop its pick.
        .onTapGesture { emptyTaps += 1 }
        .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { actions } }
    }
}

extension ChartPage where Header == EmptyView, Actions == EmptyView {
    init(range: Binding<ChartRange>?, @ViewBuilder content: () -> Content) {
        self.init(range: range, header: { EmptyView() }, content: content, actions: { EmptyView() })
    }
}

/// The top-right sliders button on a chart page. It opens the chart's adjustments sheet directly.
struct ChartCustomizeButton: View {
    let action: () -> Void

    var body: some View {
        Button("Customize Chart", systemImage: "slider.horizontal.3", action: action)
            .accessibilityIdentifier("data.chart.customize")
    }
}

extension EnvironmentValues {
    /// Counts taps on a chart page's empty space, so a chart can clear what it has picked.
    @Entry var chartPageEmptyTaps = 0
}
