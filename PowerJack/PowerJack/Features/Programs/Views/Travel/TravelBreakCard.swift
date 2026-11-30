//
//  TravelBreakCard.swift
//  PowerJack
//
//  Stands in for Up Next while a trip pauses the program with nothing to train: a break, or a travel
//  plan already done. Nothing to tap: Edit Travel is in the ••• menu.
//

import SwiftUI

struct TravelBreakCard: View {
    let trip: Trip

    var body: some View {
        Label(trip.trains ? "Travel workouts done until \(trip.end.travelDay)" : "On a break until \(trip.end.travelDay)",
              systemImage: "airplane")
            .font(.headline)
            .foregroundStyle(.secondary)
            .padding(LayoutMetrics.sectionSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .powerJackGlassPanel()
    }
}
