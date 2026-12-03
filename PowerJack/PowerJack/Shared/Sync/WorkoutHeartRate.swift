import SwiftUI

struct HeartRateSample: Codable, Sendable {
    let id: UUID
    let date: Date
    let bpm: Double
}

// A separate payload on the mirrored workout channel, independent of program edits.
struct HeartRatePacket: Codable {
    let heartRateSamples: [HeartRateSample]
}

@MainActor @Observable
final class WorkoutHeartRate {
    static let shared = WorkoutHeartRate()

    private(set) var bpm: Int? {
        didSet {
            if bpm != nil && !hasReading { hasReading = true }
            #if os(iOS)
            if bpm != oldValue {
                Task { await RestLiveActivityController.refreshHeartRate() }
            }
            #endif
        }
    }
    /// True from the first reading until `clear()`, so a short gap between samples keeps the
    /// heart rate's place on screen. It changes far less often than `bpm`.
    private(set) var hasReading = false
    @ObservationIgnored private var samples: [UUID: HeartRateSample] = [:]
    @ObservationIgnored private var refresh: Task<Void, Never>?

    func receive(_ incoming: [HeartRateSample]) {
        let now = Date.now
        for sample in incoming where sample.bpm.isFinite && sample.bpm > 0
            && sample.date <= now && sample.date > now.addingTimeInterval(-10) {
            samples[sample.id] = sample
        }
        guard refresh == nil, !samples.isEmpty else { return }
        refresh = Task {
            while !Task.isCancelled {
                let now = Date.now
                samples = samples.filter { $0.value.date > now.addingTimeInterval(-10) }
                guard let newest = samples.values.map(\.date).max() else {
                    bpm = nil
                    refresh = nil
                    return
                }
                bpm = Int((samples.values.reduce(0) { $0 + $1.bpm } / Double(samples.count)).rounded())
                // Wake early when the last sample expires between two display ticks.
                let delay = min(2, newest.addingTimeInterval(10).timeIntervalSince(now))
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    func clear() {
        refresh?.cancel()
        refresh = nil
        samples.removeAll()
        bpm = nil
        hasReading = false
    }
}

struct WorkoutHeartRateLabel: View {
    /// Nil while the reading has dropped out: the label keeps its size and shows a faint heart.
    let bpm: Int?
    var font: Font = .caption.weight(.medium)
    var showsUnit = true
    var usesZoneStyle = false

    @ScaledMetric(relativeTo: .caption2) private var heartInset: CGFloat = 1

    // Generic display bands use a reference maximum of 190 BPM.
    private var zoneStyle: (numberWeight: Font.Weight, heartScale: CGFloat, heartOpacity: Double) {
        guard let bpm else { return (.regular, 0.88, 0.25) }
        return switch bpm {
        case ..<114: (.regular, 0.88, 0.5)
        case ..<133: (.medium, 0.94, 0.625)
        case ..<152: (.semibold, 1, 0.75)
        case ..<171: (.bold, 1.06, 0.875)
        default: (.heavy, 1.12, 1)
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            if usesZoneStyle {
                Image(systemName: "heart")
                    .hidden()
                    // Reserve room for the largest outline in every zone.
                    .padding(heartInset)
                    .overlay {
                        Image(systemName: "heart")
                            .foregroundStyle(.red)
                            .scaleEffect(zoneStyle.heartScale)
                            .opacity(zoneStyle.heartOpacity)
                    }
            } else {
                Image(systemName: "heart.fill").foregroundStyle(.pink)
            }
            Group {
                if showsUnit {
                    Text("\(number) BPM")
                } else {
                    // Room for three digits, with the number right after the heart and any spare room after it.
                    Text("888")
                        .fontWeight(usesZoneStyle ? .heavy : nil)
                        .hidden()
                        .overlay(alignment: .leading) {
                            Text(number)
                                .fontWeight(usesZoneStyle ? zoneStyle.numberWeight : nil)
                        }
                }
            }
            .monospacedDigit()
        }
        .font(font)
        .fixedSize()
        // A new reading swaps the digits in place: nothing slides, fades or resizes.
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bpm.map { "Heart rate, \($0) beats per minute" } ?? "Heart rate unavailable")
    }

    private var number: String { bpm.map(String.init) ?? "" }
}
