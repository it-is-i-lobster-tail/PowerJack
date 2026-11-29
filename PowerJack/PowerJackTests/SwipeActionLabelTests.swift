//
//  SwipeActionLabelTests.swift
//  PowerJackTests
//

import Testing
import UIKit
@testable import PowerJack

@MainActor
struct SwipeActionLabelTests {
    @Test("Every word draws at the same size, so it fits inside the round button")
    func sameSizeForShortAndLongWords() {
        let short = SwipeActionLabel.picture(title: "Edit", systemImage: "pencil", scale: 3)
        let long = SwipeActionLabel.picture(title: "Include again", systemImage: "arrow.uturn.backward", scale: 3)
        #expect(short.size == CGSize(width: 42, height: 36))
        #expect(long.size == short.size)
    }

    @Test("The picture is a template, so the system tints it like its own symbols")
    func pictureIsTemplate() {
        let picture = SwipeActionLabel.picture(title: "Trash", systemImage: "trash", scale: 3)
        #expect(picture.renderingMode == .alwaysTemplate)
    }

    @Test("Each word is drawn once and reused")
    func pictureIsReused() {
        let first = SwipeActionLabel.picture(title: "Superset", systemImage: "link", scale: 3)
        let second = SwipeActionLabel.picture(title: "Superset", systemImage: "link", scale: 3)
        #expect(first === second)
    }
}
