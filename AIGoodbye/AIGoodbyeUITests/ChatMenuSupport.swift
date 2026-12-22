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
}
