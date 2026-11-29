//
//  SharedFileLink.swift
//  PowerJack
//

import SwiftUI

/// The Share button for a template or exercise. Sends a link anyone can tap to open in PowerJack,
/// or the .powerjack file (AirDrop, Save to Files) while links aren't set up.
struct SharedFileLink: View {
    let file: SharedFile

    var body: some View {
        if let url = try? SharedLink.url(for: file) {
            Menu {
                ShareLink(item: url, preview: SharePreview(file.name)) {
                    Label("Share Link", systemImage: "link")
                }
                fileLink(title: "Share File")
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        } else {
            fileLink(title: "Share")
        }
    }

    @ViewBuilder
    private func fileLink(title: String) -> some View {
        if let item = try? file.item() {
            ShareLink(item: item, preview: SharePreview(item.name)) {
                Label(title, systemImage: title == "Share" ? "square.and.arrow.up" : "doc")
            }
        }
    }
}
