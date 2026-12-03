//
//  AgeGated.swift
//  PowerJack
//
//  Shows its content unless the law requires an age check and the lifter isn't known to be 18
//  or older (see `AgeGate`).
//

import DeclaredAgeRange
import SwiftUI

struct AgeGated<Content: View>: View {
    @Environment(\.requestAgeRange) private var requestAgeRange
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppSettings.Default.appearance

    @State private var gate: AgeGate
    private let checker: AgeChecking?
    private let content: Content

    /// `checker` replaces asking iOS, for tests.
    init(gate: AgeGate? = nil, checker: AgeChecking? = nil, @ViewBuilder content: () -> Content) {
        let fixed = AgeGate.fixedAnswer
        _gate = State(initialValue: gate ?? AgeGate(defaults: fixed == nil ? .standard : nil))
        self.checker = checker ?? fixed.map(FixedAgeCheck.init)
        self.content = content()
    }

    var body: some View {
        Group {
            switch gate.state {
            case .allowed:
                content
            case .blocked(let reason):
                AgeBlockedView(reason: reason) {
                    Task { await check() }
                }
                .windowAppearance(appearance)
            }
        }
        .task { await check() }
    }

    private func check() async {
        await gate.check(with: checker ?? SystemAgeCheck(request: requestAgeRange))
    }
}

struct AgeBlockedView: View {
    let reason: AgeBlockReason
    let tryAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("PowerJack is for adults", systemImage: "18.circle")
        } description: {
            if reason.canTryAgain {
                Text("The law requires apps to confirm you're 18 or older. Apple only tells PowerJack whether you are. Your age is never stored or sent anywhere.")
            } else {
                Text("You must be 18 or older to use PowerJack.")
            }
        } actions: {
            if reason.canTryAgain {
                Button("Try Again", action: tryAgain)
                    .buttonStyle(.borderedProminent)
            }
        }
        .traceScreen("Age gate")
    }
}

#Preview("Declined") {
    AgeBlockedView(reason: .declined) {}
}

#Preview("Under 18") {
    AgeBlockedView(reason: .underage) {}
}
