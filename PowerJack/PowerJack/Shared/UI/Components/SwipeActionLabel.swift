//
//  SwipeActionLabel.swift
//  PowerJack
//

import SwiftUI

/// A swipe action's look: its symbol with the word under it, both inside the button.
///
/// On a tall row, a plain `Label` puts its word below the button, where taps don't reach.
/// Here the symbol and word are drawn as one picture and shown icon-only, so the whole
/// button holds both and takes the tap. VoiceOver still reads the word.
struct SwipeActionLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(uiImage: Self.picture(title: title, systemImage: systemImage, scale: displayScale))
        }
        .labelStyle(.iconOnly)
    }

    /// Drawn once per word, symbol and screen scale.
    private static var pictures: [String: UIImage] = [:]

    static func picture(title: String, systemImage: String, scale: CGFloat) -> UIImage {
        let key = "\(title)|\(systemImage)|\(scale)"
        if let picture = pictures[key] { return picture }
        let renderer = ImageRenderer(content:
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    // Same height for every symbol, so the words line up.
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            // Fits inside the round button.
            .frame(width: 42, height: 36)
        )
        renderer.scale = scale
        // Template, so the system tints it like its own symbols.
        let picture = (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysTemplate)
        pictures[key] = picture
        return picture
    }
}

extension Button where Label == SwipeActionLabel {
    /// A swipe action button with its symbol and word inside it.
    init(swipeAction title: String, systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) { SwipeActionLabel(title, systemImage: systemImage) }
    }
}
