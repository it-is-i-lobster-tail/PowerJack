import Foundation

/// The two gallery sections the lifter can rearrange. A tile only moves within its own section.
enum GallerySection: String, Codable {
    case favorites
    case charts
}

/// Each gallery tile's lasting key for use and pins. Built-in charts use their saved raw value, so a
/// chart added or retired later simply joins or leaves the order.
enum GalleryTileKey {
    static func chart(_ study: TrainingStudy) -> String { "chart.\(study.rawValue)" }
    static func favorite(_ id: UUID) -> String { "favorite.\(id.uuidString)" }
    static func savedGraph(_ id: UUID) -> String { "custom.\(id.uuidString)" }
    static func isSavedGraph(_ key: String) -> Bool { key.hasPrefix("custom.") }
    static let customGraph = "customGraph"
}

/// Charts the lifter dragged into place, by section: each pinned chart keeps its slot. Kept on this device only.
struct ChartPins: Codable, Equatable {
    static let storageKey = "data.chartPins"
    static let version = 1

    private var version = Self.version
    /// Section raw value → chart key → slot index.
    private var slots: [String: [String: Int]] = [:]

    init() {}

    /// Empty for missing, unreadable or other-version data.
    init(data: Data) {
        guard let saved = try? JSONDecoder().decode(Self.self, from: data), saved.version == Self.version else {
            self.init()
            return
        }
        self = saved
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    subscript(section: GallerySection) -> [String: Int] { slots[section.rawValue] ?? [:] }

    /// Pins the chart to `slot`. A chart already pinned there moves one slot later, and so on down the line.
    func pinning(_ key: String, at slot: Int, in section: GallerySection) -> Self {
        var pins = self[section]
        pins[key] = nil
        var moving = key
        var target = max(0, slot)
        while let held = pins.first(where: { $0.value == target })?.key {
            pins[moving] = target
            moving = held
            target += 1
        }
        pins[moving] = target
        var updated = self
        updated.slots[section.rawValue] = pins
        return updated
    }

    /// A chart dragged into the other section: it leaves its old section's pins and is pinned at `slot` in
    /// the new one, under its key there (a favorite and its plain chart have different keys).
    func moving(_ key: String, from: GallerySection, to newKey: String, at slot: Int, in section: GallerySection) -> Self {
        keeping(from) { $0 != key }.pinning(newKey, at: slot, in: section)
    }

    /// Drops the pins of charts that are gone, such as an unstarred favorite or a deleted saved graph.
    func keeping(_ section: GallerySection, where keep: (String) -> Bool) -> Self {
        var updated = self
        updated.slots[section.rawValue] = self[section].filter { keep($0.key) }
        return updated
    }
}

enum ChartOrder {
    /// A section's order: pinned charts sit in their slots, and the rest fill the open slots by score,
    /// highest first. Ties, including charts never used, keep their order in `keys`. A pin past the end
    /// falls to the end. Pins for charts not in `keys` are ignored.
    static func arranged(_ keys: [String], scores: [String: Double], pins: [String: Int]) -> [String] {
        let present = Set(keys)
        let pinned = pins.filter { present.contains($0.key) }
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
        let free = keys.enumerated()
            .filter { pins[$0.element] == nil }
            .sorted { lhs, rhs in
                let (left, right) = (scores[lhs.element] ?? 0, scores[rhs.element] ?? 0)
                return left != right ? left > right : lhs.offset < rhs.offset
            }
            .map(\.element)

        var result: [String] = []
        var nextPin = 0
        var nextFree = 0
        while result.count < keys.count {
            if nextPin < pinned.count, pinned[nextPin].value <= result.count || nextFree == free.count {
                result.append(pinned[nextPin].key)
                nextPin += 1
            } else {
                result.append(free[nextFree])
                nextFree += 1
            }
        }
        return result
    }
}
