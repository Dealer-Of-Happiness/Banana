//
//  AIGoodbyeSetupDownloadTests.swift
//  AIGoodbyeUITests
//
//  What Setup offers is what it downloads, and a download can be stopped
//  and removed for good.
//

import XCTest

final class AIGoodbyeSetupDownloadTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(download: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-hasAcceptedTerms", "YES", "-hasSeenSetup", "NO"]
        app.launchEnvironment["AIG_FORCE_NO_AI"] = "1"
        // An 8 GB iPad: the suggestion for documents is a larger model than
        // the one Setup starts out with.
        app.launchEnvironment["AIG_MEMORY_LIMIT_GB"] = "8.6"
        if download { app.launchEnvironment["AIG_SIM_TEST_DOWNLOAD"] = "1" }
        app.launch()
        return app
    }

    /// The suggestion page used to go on showing the model Setup started
    /// with, 1.8 GB, while its button downloaded the 5.2 GB one it had
    /// chosen.
    @MainActor
    func testTheSuggestionShowsTheModelItDownloadsAndItCanBeRemoved() throws {
        let app = launch(download: true)
        let suggest = app.buttons["Show My Suggestion"].firstMatch
        guard suggest.waitForExistence(timeout: 20) else {
            throw XCTSkip("Setup opens only where no model is installed")
        }
        app.buttons["Ask About Documents"].firstMatch.tap()
        suggest.tap()
        let download = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download '")).firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 8))
        XCTAssertTrue(download.label.hasPrefix("Download Gemma 4 E4B"), download.label)
        download.tap()

        let remove = app.buttons["remove-download"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 30), "A running download can be removed from the chat")
        remove.tap()
        let confirm = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let chip = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Downloading ")).firstMatch
        XCTAssertTrue(chip.waitForNonExistence(timeout: 20), "The download is gone")
        XCTAssertFalse(remove.exists)

        app.terminate()
        let again = launch(download: true)
        XCTAssertTrue(again.buttons["Chats menu"].waitForExistence(timeout: 20))
        sleep(8)
        XCTAssertFalse(again.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Downloading ")).firstMatch.exists,
            "A removed download does not come back after a relaunch")
        again.terminate()
    }
}
