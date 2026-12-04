//
//  WindowTapObserver.swift
//  PowerJack
//
//  Watches every tap in the window without blocking it.
//

import SwiftUI
import UIKit

/// Adds a window-wide tap recognizer that sees taps without blocking them or any other gesture.
/// Taps in a text field are left out, since they move focus or start typing. Taps in an alert are left out
/// too: closing the keyboard moves the alert, so a tap on its button would land nowhere.
struct WindowTapObserver: UIViewRepresentable {
    /// Called with the tapped window.
    let onTap: (UIView) -> Void

    func makeUIView(context: Context) -> InstallerView { InstallerView(onTap: onTap) }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        uiView.onTap = onTap
    }

    final class InstallerView: UIView, UIGestureRecognizerDelegate {
        var onTap: (UIView) -> Void

        private lazy var recognizer: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            return recognizer
        }()

        init(onTap: @escaping (UIView) -> Void) {
            self.onTap = onTap
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let window = recognizer.view else { return }
            onTap(window)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            !touch.isInTextInput && !touch.isInAlert
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

extension UITouch {
    /// Whether the touch landed in a text field or text view.
    var isInTextInput: Bool {
        var view = self.view
        while let current = view {
            if current is UITextField || current is UITextView { return true }
            view = current.superview
        }
        return false
    }

    /// Whether the touch landed in an alert, such as one with a name field and a Save button.
    var isInAlert: Bool {
        var responder: UIResponder? = view
        while let current = responder {
            if current is UIAlertController { return true }
            responder = current.next
        }
        return false
    }
}
