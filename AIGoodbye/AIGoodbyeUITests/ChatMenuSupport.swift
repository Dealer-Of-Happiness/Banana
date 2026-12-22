//
//  ChatMenuSupport.swift
//  AIGoodbyeUITests
//
//  The chat's menu, for every test that needs something from it. Since
//  4.0 the model picker is the menu's first item (the toolbar's place
//  went to New Chat), and Regenerate is a button under the newest answer.
//

import XCTest

extension XCUIApplication {
    /// The button that opens the chat's menu: iOS 27's own overflow menu
    /// ("More"), or the app's ellipsis before that.
    @MainActor
    var chatMenuButton: XCUIElement {
        buttons.matching(NSPredicate(
            format: "label == %@ OR label == %@ OR label == %@", "More", "Chat options", "Chat Options")).firstMatch
    }

    /// "Model" in the open chat menu. By identifier, and by its title for
    /// a system that does not hand a menu item's identifier on.
    @MainActor
    var chatMenuModelItem: XCUIElement {
        buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@", "chat-menu-model", "Model", "Model,")).firstMatch
    }

    /// Opens the model picker from the chat's menu.
    @MainActor
    @discardableResult
    func openModelPicker(timeout: TimeInterval = 5) -> Bool {
        let menu = chatMenuButton
        guard menu.waitForExistence(timeout: timeout) else { return false }
        menu.tap()
        let model = chatMenuModelItem
        guard model.waitForExistence(timeout: timeout) else { return false }
        model.tap()
        return true
    }

    /// The button that asks again: under the newest answer, or under a
    /// question that got none.
    @MainActor
    var regenerateButton: XCUIElement {
        buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier == %@", "answer-regenerate", "question-try-again")).firstMatch
    }

    /// The button that closes a sheet which only shows something.
    @MainActor
    var sheetCloseButton: XCUIElement {
        buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Close", "Done")).firstMatch
    }

    /// The list's New Chat button. Since 4.0 the chat's bar has a button of
    /// the same name, which is always there: a test that asks whether the
    /// list is open, or starts a chat from the list, means this one.
    @MainActor
    var listNewChatButton: XCUIElement {
        buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "New Chat", "chat-new-chat")).firstMatch
    }

    /// Gets past what a new install shows first, the terms and then Setup,
    /// however long the launch takes, and returns when the chat can be
    /// used.
    ///
    /// Every test class used to wait four seconds for the terms and three
    /// for Setup. On a Mac busy with other builds the first launch of a
    /// new install takes longer than that: the terms came up after the
    /// test had stopped looking for them, and whichever test ran first in
    /// its class failed waiting for the chat (the "intermittent"
    /// `testADismissedMemoryOfferSavesNothing` is first in its class).
    @MainActor
    func passFirstRunIfShown(timeout: TimeInterval = 90) {
        let agree = buttons["Agree and Continue"].firstMatch
        let setup = navigationBars["Set Up"].firstMatch
        let menu = buttons["Chats menu"].firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if agree.exists {
                agree.tap()
                // Setup follows the terms after a moment, where there is
                // no model yet: wait for it rather than take the chat
                // under it for ready.
                _ = setup.waitForExistence(timeout: 6)
                continue
            }
            if setup.exists {
                for label in ["Not Now", "Close"] where buttons[label].firstMatch.exists {
                    buttons[label].firstMatch.tap()
                    break
                }
                _ = setup.waitForNonExistence(timeout: 8)
                continue
            }
            if menu.exists && menu.isHittable { return }
            usleep(300_000)
        }
    }
}
