//
//  MacPolishTests.swift
//  AIGoodbyeTests
//
//  The Mac app's later rules that are plain functions: the View menu's
//  text size, the window's title, moving between chats from the keyboard,
//  and when Devices leads with sharing. They are compiled on every
//  platform, so these run on the iOS Simulator as well as on the Mac.
//

import Foundation
import SwiftUI
import UIKit
import Testing
@testable import AIGoodbye

@MainActor
struct MacPolishTests {

    // MARK: - Text size

    @Test func actualSizeIsTheMacsOwnSize() {
        #expect(MacTextSize.scale(for: 0) == 1)
        #expect(MacTextSize.steps.contains(0))
        #expect(MacTextSize.scales.count == MacTextSize.steps.count)
    }

    @Test func everyStepIsLargerThanTheOneBefore() {
        let scales = MacTextSize.steps.map { MacTextSize.scale(for: $0) }
        for (smaller, larger) in zip(scales, scales.dropFirst()) {
            #expect(smaller < larger)
        }
    }

    @Test func biggerAndSmallerStopAtTheEnds() {
        let top = MacTextSize.steps.upperBound
        let bottom = MacTextSize.steps.lowerBound
        #expect(MacTextSize.bigger(than: 0) == 1)
        #expect(MacTextSize.smaller(than: 0) == -1)
        #expect(MacTextSize.bigger(than: top) == top)
        #expect(MacTextSize.smaller(than: bottom) == bottom)
        #expect(!MacTextSize.canGrow(from: top))
        #expect(!MacTextSize.canShrink(from: bottom))
        #expect(MacTextSize.canGrow(from: 0))
        #expect(MacTextSize.canShrink(from: 0))
    }

    @Test func aStoredStepOutOfRangeIsBroughtBack() {
        #expect(MacTextSize.clamped(99) == MacTextSize.steps.upperBound)
        #expect(MacTextSize.clamped(-99) == MacTextSize.steps.lowerBound)
        #expect(MacTextSize.scale(for: 99) == MacTextSize.scales.last)
        #expect(MacTextSize.scale(for: -99) == MacTextSize.scales.first)

        let suite = "MacPolishTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        // Nothing stored: actual size.
        #expect(MacTextSize.stored(in: defaults) == 0)
        defaults.set(3, forKey: MacTextSize.key)
        #expect(MacTextSize.stored(in: defaults) == 3)
        defaults.set(40, forKey: MacTextSize.key)
        #expect(MacTextSize.stored(in: defaults) == MacTextSize.steps.upperBound)
        defaults.set("large", forKey: MacTextSize.key)
        #expect(MacTextSize.stored(in: defaults) == 0)
    }

    @Test func sizesAreRoundedToTheHalfPoint() {
        #expect(MacTextSize.points(13, scale: 1.1) == 14.5)
        #expect(MacTextSize.points(13, scale: 1.2) == 15.5)
        #expect(MacTextSize.points(13, scale: 0.85) == 11)
        #expect(MacTextSize.points(10, scale: 1.35) == 13.5)
    }

    @Test func atActualSizeNothingReplacesTheSystemsStyles() {
        // This is every iPhone and iPad: the scale is always 1 there, and
        // text must keep its Dynamic Type style.
        #expect(MacTextSize.font(.body, scale: 1) == nil)
        #expect(MacTextSize.font(.caption1, scale: 1, weight: .semibold, design: .monospaced) == nil)
        for role in DS.TextRole.allCases {
            #expect(role.font(macTextScale: 1) == role.font, "\(role)")
        }
    }

    @Test func aChosenSizeReplacesEveryRolesFont() {
        for role in DS.TextRole.allCases {
            #expect(role.font(macTextScale: 1.35) != role.font, "\(role)")
            #expect(role.font(macTextScale: 1.35) != role.font(macTextScale: 0.85), "\(role)")
        }
        let base = UIFont.preferredFont(forTextStyle: .body).pointSize
        #expect(MacTextSize.font(.body, scale: 1.5) == Font.system(
            size: MacTextSize.points(base, scale: 1.5), weight: .regular, design: .default
        ))
        // Headline keeps its weight when it is sized by hand.
        let headline = UIFont.preferredFont(forTextStyle: .headline).pointSize
        #expect(MacTextSize.font(.headline, scale: 1.2) == Font.system(
            size: MacTextSize.points(headline, scale: 1.2), weight: .semibold, design: .default
        ))
    }

    // MARK: - The window's title

    private func title(_ chat: String?, isPrivate: Bool = false) -> String {
        MacWindowTitle.title(chatTitle: chat, isPrivate: isPrivate, appName: "AiGoodbye", privateName: "Private Chat")
    }

    @Test func theWindowIsNamedAfterTheChat() {
        #expect(title("Ferry times to Lindau") == "Ferry times to Lindau")
        #expect(title("  Ferry times\nto Lindau ") == "Ferry times to Lindau")
    }

    @Test func withoutAChatTheWindowHasTheAppsName() {
        #expect(title(nil) == "AiGoodbye")
        #expect(title("") == "AiGoodbye")
        #expect(title("  \n ") == "AiGoodbye")
    }

    @Test func aPrivateChatIsNeverNamedByItsText() {
        #expect(title("What Mara Lindqvist asked about", isPrivate: true) == "Private Chat")
        #expect(title(nil, isPrivate: true) == "Private Chat")
    }

    @Test func aLongTitleIsCutForTheTitleBar() {
        let long = String(repeating: "Bregenz and Konstanz by boat ", count: 6)
        let cut = title(long)
        #expect(cut.count <= MacWindowTitle.maximumCharacters)
        #expect(cut.hasSuffix("\u{2026}"))
        #expect(cut.hasPrefix("Bregenz and Konstanz by boat"))
        // Exactly at the limit: left alone.
        let exact = String(repeating: "a", count: MacWindowTitle.maximumCharacters)
        #expect(title(exact) == exact)
    }

    // MARK: - Next Chat and Previous Chat

    @Test func nextAndPreviousMoveThroughTheListAndRoundItsEnds() {
        let ids = ["newest", "middle", "oldest"]
        #expect(MacChatOrder.neighbour(of: "newest", in: ids, forward: true) == "middle")
        #expect(MacChatOrder.neighbour(of: "middle", in: ids, forward: true) == "oldest")
        #expect(MacChatOrder.neighbour(of: "oldest", in: ids, forward: true) == "newest")
        #expect(MacChatOrder.neighbour(of: "newest", in: ids, forward: false) == "oldest")
        #expect(MacChatOrder.neighbour(of: "middle", in: ids, forward: false) == "newest")
    }

    @Test func withNoChatInFrontTheListIsEnteredAtAnEnd() {
        let ids = ["newest", "middle", "oldest"]
        #expect(MacChatOrder.neighbour(of: nil, in: ids, forward: true) == "newest")
        #expect(MacChatOrder.neighbour(of: nil, in: ids, forward: false) == "oldest")
        // A chat that is not in this list (a private one) counts as none.
        #expect(MacChatOrder.neighbour(of: "elsewhere", in: ids, forward: true) == "newest")
    }

    @Test func thereIsNowhereToGoFromTheOnlyChat() {
        #expect(MacChatOrder.neighbour(of: "only", in: ["only"], forward: true) == nil)
        #expect(MacChatOrder.neighbour(of: "only", in: ["only"], forward: false) == nil)
        #expect(MacChatOrder.neighbour(of: String?.none, in: [String](), forward: true) == nil)
    }

    // MARK: - Devices on a Mac

    @Test func devicesLeadsWithSharingOnlyOnAMacThatHasNeverShared() {
        #expect(MacSharingIntro.isShown(isMac: true, isSharing: false, hasPairedDevices: false))
        // Sharing already, or a device paired once: the ordinary screen.
        #expect(!MacSharingIntro.isShown(isMac: true, isSharing: true, hasPairedDevices: false))
        #expect(!MacSharingIntro.isShown(isMac: true, isSharing: false, hasPairedDevices: true))
        // Never on an iPhone or iPad.
        #expect(!MacSharingIntro.isShown(isMac: false, isSharing: false, hasPairedDevices: false))
    }
}
