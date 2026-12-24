//
//  ChatBarLayout.swift
//  AIGoodbye
//
//  What the chat's title bar holds, by the room it has.
//
//  The bar has the chat list's button, the title with the model under
//  it, New Chat and the menu. On an iPhone SE with Display Zoom (320
//  points) and a large text size the three buttons left the title 105
//  points: "Neuer C...", "Privater...", and under it "Qwen3.5
//  Vision...". The words are what the bar is for, so where room is
//  tight New Chat moves into the menu, as its first item, and the model
//  is named without the word every model of its family shares.
//

import Foundation

nonisolated enum ChatBarLayout {
    /// New Chat has its own button in the bar. Where room is tight it
    /// is the first item of the menu instead.
    static func showsNewChatInBar(_ room: DS.Room) -> Bool {
        !room.isTight
    }

    /// The model's name for the line under the title: whole where there
    /// is room, short where there is not.
    static func modelName(_ name: String, room: DS.Room) -> String {
        room.isTight ? shortModelName(name) : name
    }

    /// "Qwen3.5 Vision 0.8B" as "Qwen3.5 0.8B": without "Vision", which
    /// says what the model can do and not which one it is. The menu's
    /// Model item and the model list keep the whole name.
    static func shortModelName(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0 != "Vision" }
        // A name that is nothing but the word stays as it is.
        return words.isEmpty ? name : words.joined(separator: " ")
    }
}
