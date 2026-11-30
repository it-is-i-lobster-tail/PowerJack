//
//  TravelBreakCard.swift
//  PowerJack
//
//  Stands in for Up Next while a break trip pauses the program. Nothing to tap: Edit Travel is in the
//  ••• menu.
//

import SwiftUI

struct TravelBreakCard: View {
    let trip: Trip

    var body: some View {
        Label("On a break until \(trip.end.travelDay)", systemImage: "airplane")
            .font(.headline)
            .foregroundStyle(.secondary)
            .padding(LayoutMetrics.sectionSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .powerJackGlassPanel()
    }
}
