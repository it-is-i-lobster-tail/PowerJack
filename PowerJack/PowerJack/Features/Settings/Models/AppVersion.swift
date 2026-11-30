//
//  AppVersion.swift
//  PowerJack
//
//  The app's version and build, like 1.0.129 (134), shown in Settings > About and the trace log.
//

import Foundation

nonisolated enum AppVersion {
    /// This build's version, read from the app's Info.plist.
    static var current: String {
        let info = Bundle.main.infoDictionary
        return label(
            version: info?["CFBundleShortVersionString"] as? String,
            build: info?["CFBundleVersion"] as? String
        )
    }

    /// The marketing version with the build number in parentheses. A missing build is left off.
    static func label(version: String?, build: String?) -> String {
        let version = version.nonEmpty ?? "?"
        guard let build = build.nonEmpty else { return version }
        return "\(version) (\(build))"
    }
}

private extension Optional<String> {
    var nonEmpty: String? {
        guard let self, !self.isEmpty else { return nil }
        return self
    }
}
