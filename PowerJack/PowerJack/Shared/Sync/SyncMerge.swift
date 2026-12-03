//
//  SyncMerge.swift
//  PowerJack
//
//  Folds one copy of a row into another, child by child, so nothing either copy holds is lost.
//

import Foundation
import SwiftData

/// How a row's children find their match in the other copy.
nonisolated enum SyncMatch {
    /// Two copies of the same row: children match by sync ID.
    case syncID
    /// The same day planned on two devices: children match by their place in it.
    case place
}

enum SyncMerge {
    /// Folds `others` into `rows`: each one with a match merges into it, the rest move over.
    static func fold<Row: AnyObject>(
        _ others: [Row],
        into rows: [Row],
        key: (Row) -> AnyHashable?,
        merge: (Row, Row) -> Void,
        move: (Row) -> Void
    ) {
        var byKey: [AnyHashable: Row] = [:]
        for row in rows {
            if let key = key(row), byKey[key] == nil { byKey[key] = row }
        }
        for other in others {
            if let key = key(other), let match = byKey[key] {
                merge(match, other)
            } else {
                move(other)
            }
        }
    }
}

extension PersistentModel {
    /// Writes `value` only when it differs. Writing an equal value still marks the row changed, so
    /// it's saved again and every screen showing it redraws: on the watch, a program from the iPhone
    /// that matched what it had rewrote every row each time it came.
    func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}
