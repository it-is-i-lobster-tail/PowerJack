//
//  StatusProviding.swift
//  PowerJack
//
//  Created by Codex on 7/17/26.
//

protocol StatusProviding {
    var status: Status { get }
    /// Whether it's the one `Collection.active` finds. Usually just an active status.
    var countsAsActive: Bool { get }
}

extension StatusProviding {
    var countsAsActive: Bool { status == .active }
}
