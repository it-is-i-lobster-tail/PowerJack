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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let range { ChartRangePicker(range: range, choices: ranges, segmented: true) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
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
