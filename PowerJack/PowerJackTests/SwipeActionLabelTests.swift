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
        #expect(short.size == SwipeActionLabel.size)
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

    /// Every swipe word used in the app, with its symbol.
    static let words: [(String, String)] = [
        ("Change", "slider.horizontal.3"), ("Delete", "trash"), ("Edit", "pencil"),
        ("Remove", "minus.circle"), ("Superset", "link"), ("Trash", "trash"),
        ("Unstack", "square.split.1x2"), ("Hide", "eye.slash"), ("Show", "eye"),
        ("Skip", "forward"), ("Skip", "hand.raised.fill"), ("Unarchive", "tray.and.arrow.up"),
        ("Include again", "arrow.uturn.backward"),
    ]

    @Test("Every word and symbol stays clear of the round button's edge", arguments: words)
    func clearOfTheEdge(title: String, systemImage: String) throws {
        let scale: CGFloat = 3
        let picture = SwipeActionLabel.picture(title: title, systemImage: systemImage, scale: scale)
        let image = try #require(picture.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        // The button is a 50pt circle centred on the picture; ask for a 4pt clear margin.
        let allowed: CGFloat = 25 - 4
        var farthest: CGFloat = 0
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 40 {
                let dx = (CGFloat(x) + 0.5) / scale - CGFloat(width) / scale / 2
                let dy = (CGFloat(y) + 0.5) / scale - CGFloat(height) / scale / 2
                farthest = max(farthest, (dx * dx + dy * dy).squareRoot())
            }
        }
        #expect(farthest > 0, "\(title) drew nothing")
        #expect(farthest <= allowed, "\(title) reaches \(farthest)pt from the centre")
    }
}
