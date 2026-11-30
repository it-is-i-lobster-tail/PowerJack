//
//  AppVersionTests.swift
//  PowerJackTests
//

import Testing
@testable import PowerJack

struct AppVersionTests {
    @Test func versionAndBuild() {
        #expect(AppVersion.label(version: "1.0.129", build: "134") == "1.0.129 (134)")
    }

    @Test func missingBuildShowsVersionOnly() {
        #expect(AppVersion.label(version: "1.0.129", build: nil) == "1.0.129")
        #expect(AppVersion.label(version: "1.0.129", build: "") == "1.0.129")
    }

    @Test func missingVersionShowsPlaceholder() {
        #expect(AppVersion.label(version: nil, build: "134") == "? (134)")
    }

    @Test func currentReadsTheBundle() {
        #expect(!AppVersion.current.isEmpty)
        #expect(!AppVersion.current.hasPrefix("?"))
    }
}
