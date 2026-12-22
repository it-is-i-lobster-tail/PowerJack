import Foundation
import SwiftData

/// A dated observation, independent of PowerJack's program and workout lifecycle.
@Model
final class ImportedSet {
    // Speeds up fetches that filter or sort by these. Local store only: iCloud records carry no indexes.
    // Indexes alone don't change the model's hash, so the hash modifier below makes existing stores migrate and build them.
    #Index<ImportedSet>([\.trainingDay], [\.exerciseKey])

    var sourceKey = ""
    var sourceExercise = ""
    var sourceCategory = ""
    @Attribute(hashModifier: "indexes-1")
    var trainingDay = ""
    var exerciseKey = ""
    var exerciseName = ""
    var muscle = ""
    var reps: Int?
    var weightTenthsPounds: Int?
    var durationSeconds: Int?
    var distance: Double?
    var distanceUnit = ""
    var comment = ""
    var sourceOrder = 0

    init() {}
}

extension ImportedSet {
    /// The latest day with any imported training.
    static func lastDay(in context: ModelContext) -> Date? {
        lastDay(matching: nil, in: context)
    }

    /// The latest day with an imported weighted set of the exercise with this sync key.
    static func lastDay(of exerciseKey: String, in context: ModelContext) -> Date? {
        lastDay(matching: #Predicate {
            $0.exerciseKey == exerciseKey && $0.weightTenthsPounds != nil && $0.reps != nil
        }, in: context)
    }

    private static func lastDay(matching predicate: Predicate<ImportedSet>?, in context: ModelContext) -> Date? {
        var descriptor = FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.trainingDay, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let day = (try? context.fetch(descriptor))?.first?.trainingDay else { return nil }
        return try? Date.ISO8601FormatStyle(timeZone: .current).year().month().day().parse(day)
    }
}
