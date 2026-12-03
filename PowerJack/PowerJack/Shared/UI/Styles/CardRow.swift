//
//  CardRow.swift
//  PowerJack
//
//  A list row drawn as its own frosted card.
//

import SwiftUI

extension View {
    /// Shows this list row as a frosted card with no separator, as in the program and template lists.
    func cardRow() -> some View {
        listRowBackground(
            RoundedRectangle(cornerRadius: LayoutMetrics.cardCornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
    }
}
