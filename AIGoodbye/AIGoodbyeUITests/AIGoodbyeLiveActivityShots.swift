//
//  AIGoodbyeLiveActivityShots.swift
//  AIGoodbyeUITests
//
//  Pictures of the two Live Activities as the system draws them: a meeting
//  being recorded (running and paused) and a model being downloaded
//  (moving, and waiting for Wi-Fi). The app is launched with
//  AIG_DEMO_ACTIVITY, which puts the activity up without a meeting or a
//  multi-gigabyte download; the app is then left, and the Lock Screen's
//  list is pulled down, where Live Activities are shown on every iPhone
//  (the Dynamic Island exists only on some).
//
//  Opt-in, like the other screenshot tours: it writes to the directory
//  named by AIG_SHOTS_DIR (pass it to xcodebuild as
//  TEST_RUNNER_AIG_SHOTS_DIR) and is skipped without it. It also checks
//  that each activity is really on screen, by its text.
//

import XCTest

final class AIGoodbyeLiveActivityShots: XCTestCase {

    @MainActor
    private func show(_ demo: String, expecting text: String, named name: String, in directory: String) {
        let app = XCUIApplication()
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        app.launchEnvironment["AIG_DEMO_ACTIVITY"] = demo
        app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Conversations menu"].waitForExistence(timeout: 20))
        // The activity is asked for when storage is ready, and the
        // system only starts one for an app that is in front: on a busy
        // Simulator a cold launch needs a moment longer than the first
        // screen does.
        sleep(8)
        XCUIDevice.shared.press(.home)
        sleep(1)

        // Notification Center: the Lock Screen's list, pulled down from
        // the top edge.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.0))
        let middle = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.75))
        top.press(forDuration: 0.1, thenDragTo: middle)
        sleep(2)

        let shown = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        XCTAssertTrue(shown.waitForExistence(timeout: 10), "The \(demo) Live Activity is on the Lock Screen")

        let url = URL(fileURLWithPath: directory).appendingPathComponent("live-activity-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)

        XCUIDevice.shared.press(.home)
        // Ending the app ends its activities (LiveActivityCenter), so the
        // next one starts from a clean Lock Screen.
        app.terminate()
        sleep(1)
    }

    @MainActor
    func testScreenshots() throws {
        guard let directory = ProcessInfo.processInfo.environment["AIG_SHOTS_DIR"] else {
            throw XCTSkip("screenshots are opt-in")
        }
        continueAfterFailure = true
        show("recording", expecting: "Stop and save", named: "recording", in: directory)
        show("paused", expecting: "Paused", named: "paused", in: directory)
        show("download", expecting: "left", named: "download", in: directory)
        show("waiting", expecting: "Waiting for Wi-Fi", named: "waiting", in: directory)
    }
}
