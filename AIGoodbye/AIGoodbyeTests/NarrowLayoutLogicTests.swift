//
//  NarrowLayoutLogicTests.swift
//  AIGoodbyeTests
//
//  The decisions a layout makes from the room it has: the window's width
//  and the text size together (`DS.Room`). 4.0 asked only whether the
//  text was at an accessibility size, which left out an iPhone SE with
//  Display Zoom (320 points) at the largest ordinary size: cards two to
//  a row with titles in four pieces, a title bar that read "Neuer C...".
//

import SwiftUI
import Testing
@testable import AIGoodbye

struct NarrowLayoutLogicTests {

    private func room(_ width: CGFloat, _ size: DynamicTypeSize) -> DS.Room {
        DS.Room(width: width, textSize: size)
    }

    // MARK: Room

    @Test func ordinaryPhonesAtTheDefaultSizeAreNotTight() {
        for width: CGFloat in [320, 375, 393, 402, 430, 440] {
            #expect(!room(width, .large).isTight, "\(width) pt at the default size")
        }
        // Nor an iPad, at any ordinary size.
        #expect(!room(820, .xxxLarge).isTight)
    }

    /// The tester's phone: 320 points with the text one size up or more.
    @Test func aZoomedSmallPhoneWithLargeTextIsTight() {
        #expect(room(320, .xLarge).isTight)
        #expect(room(320, .xxLarge).isTight)
        #expect(room(320, .xxxLarge).isTight)
    }

    @Test func aStandardPhoneIsTightOnlyAtTheLargestOrdinarySize() {
        #expect(!room(375, .xLarge).isTight)
        #expect(!room(375, .xxLarge).isTight)
        #expect(room(375, .xxxLarge).isTight)
        #expect(!room(393, .xxLarge).isTight)
        #expect(room(393, .xxxLarge).isTight)
        #expect(!room(430, .xxxLarge).isTight)
    }

    @Test func everyAccessibilitySizeIsTightWhateverTheWidth() {
        for size in [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5] {
            #expect(room(1_024, size).isTight)
            // And where nothing measured the window (a preview, a view
            // drawn in a test), as it always was.
            #expect(room(.infinity, size).isTight)
        }
        #expect(!room(.infinity, .xxxLarge).isTight)
    }

    @Test func theTextScaleFollowsTheSystemsBodySizes() {
        #expect(room(320, .large).textScale == 1)
        #expect(abs(room(320, .xxxLarge).textScale - 23.0 / 17.0) < 0.001)
        #expect(abs(room(320, .xxxLarge).widthInText - 236.5) < 0.1)
        // Larger text never means more room.
        let sizes: [DynamicTypeSize] = [
            .xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge,
            .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5,
        ]
        let widths = sizes.map { room(375, $0).widthInText }
        #expect(widths == widths.sorted(by: >))
    }

    @Test func columnsFitWhileEachIsWideEnoughForItsWords() {
        // Two cards on a 375 pt phone at the default size: 165 pt each.
        #expect(room(375, .large).fits(columns: 2, minimum: 130, spacing: 12, margins: 32))
        // The same two at the largest ordinary size are 122 pt of text.
        #expect(!room(375, .xxxLarge).fits(columns: 2, minimum: 130, spacing: 12, margins: 32))
        #expect(!room(375, .large).fits(columns: 0, minimum: 130, spacing: 12, margins: 32))
    }

    // MARK: The empty chat's cards

    @Test func theCardsAreRowsWhereTwoWouldBreakTheirTitles() {
        // As reported: 320 pt, large text, two cards of 138 pt.
        #expect(QuickActionLayout.usesRows(room(320, .xxxLarge)))
        #expect(QuickActionLayout.usesRows(room(320, .xLarge)))
        #expect(QuickActionLayout.usesRows(room(375, .xxxLarge)))
        #expect(QuickActionLayout.usesRows(room(375, .accessibility3)))
    }

    @Test func theCardsStayInColumnsOnOrdinaryPhones() {
        for width: CGFloat in [320, 375, 393, 430] {
            #expect(!QuickActionLayout.usesRows(room(width, .large)), "\(width) pt")
        }
        #expect(!QuickActionLayout.usesRows(room(393, .xxLarge)))
        #expect(!QuickActionLayout.usesRows(room(1_024, .xxxLarge)))
    }

    // MARK: The chat's title bar

    @Test func newChatLeavesTheBarWhereTheTitleNeedsItsPlace() {
        #expect(ChatBarLayout.showsNewChatInBar(room(393, .large)))
        #expect(ChatBarLayout.showsNewChatInBar(room(320, .large)))
        #expect(!ChatBarLayout.showsNewChatInBar(room(320, .xxxLarge)))
        #expect(!ChatBarLayout.showsNewChatInBar(room(393, .accessibility1)))
    }

    @Test func theModelIsNamedShortWhereRoomIsTight() {
        #expect(ChatBarLayout.modelName("Qwen3.5 Vision 0.8B", room: room(393, .large)) == "Qwen3.5 Vision 0.8B")
        #expect(ChatBarLayout.modelName("Qwen3.5 Vision 0.8B", room: room(320, .xxxLarge)) == "Qwen3.5 0.8B")
        #expect(ChatBarLayout.shortModelName("Qwen3.5 Vision 0.8B Lite") == "Qwen3.5 0.8B Lite")
        #expect(ChatBarLayout.shortModelName("Smol Vision 500M") == "Smol 500M")
        // Names without the word, and a name that is only the word.
        #expect(ChatBarLayout.shortModelName("Gemma 4 E2B") == "Gemma 4 E2B")
        #expect(ChatBarLayout.shortModelName("Apple Intelligence") == "Apple Intelligence")
        #expect(ChatBarLayout.shortModelName("Vision") == "Vision")
        // Every built-in model still has a name of its own when short.
        let short = AIModel.builtInModels.map { ChatBarLayout.shortModelName($0.name) }
        #expect(Set(short).count == short.count)
        #expect(short.allSatisfy { !$0.isEmpty })
    }

    // MARK: Whole words

    @Test func aTitleIsSetWordByWordWithItsSpaces() {
        #expect(DSWords.pieces(of: "Umgebung beschreiben") == ["Umgebung ", "beschreiben"])
        #expect(DSWords.pieces(of: "Ein Gespräch übersetzen") == ["Ein ", "Gespräch ", "übersetzen"])
        #expect(DSWords.pieces(of: "Ein Gespräch übersetzen").joined() == "Ein Gespräch übersetzen")
        // No spaces, no pieces to keep whole: Japanese breaks anywhere.
        #expect(DSWords.pieces(of: "画像を分析") == ["画像を分析"])
        #expect(DSWords.pieces(of: "  Two  spaces ").joined() == "Two spaces")
        #expect(DSWords.pieces(of: "").isEmpty)
    }

    // MARK: The tile beside a row's words

    @Test func theTileIsCentredWhereThereIsRoomAndAtTheFirstLineWhereItIsTight() {
        // One line of body text beside a 30 pt tile: centred, as ever.
        let short = DSTileBeside.tileTop(
            rowHeight: 30, tile: 30, wordsHeight: 22, wordsTop: 4, firstBaseline: 17, firstLineMiddle: 6,
            sitsAtFirstLine: true)
        #expect(short == 0)
        // A title and one line under it (50 pt beside a 40 pt tile):
        // still centred, even where room is tight.
        let twoLines = DSTileBeside.tileTop(
            rowHeight: 50, tile: 40, wordsHeight: 50, wordsTop: 0, firstBaseline: 24, firstLineMiddle: 8,
            sitsAtFirstLine: true)
        #expect(twoLines == 5)
        // Seven lines of large text (210 pt) beside a 40 pt tile, where
        // room is tight: the tile's middle is the first line's middle,
        // not the block's.
        let tall = DSTileBeside.tileTop(
            rowHeight: 210, tile: 40, wordsHeight: 210, wordsTop: 0, firstBaseline: 24, firstLineMiddle: 8,
            sitsAtFirstLine: true)
        #expect(tall == 0)
        let tallSmallTile = DSTileBeside.tileTop(
            rowHeight: 300, tile: 30, wordsHeight: 300, wordsTop: 0, firstBaseline: 40, firstLineMiddle: 12,
            sitsAtFirstLine: true)
        #expect(tallSmallTile == 13)
        // The same tall row where there is room: centred, as it was in
        // 4.0. An ordinary phone's rows do not move.
        let roomy = DSTileBeside.tileTop(
            rowHeight: 210, tile: 40, wordsHeight: 210, wordsTop: 0, firstBaseline: 24, firstLineMiddle: 8,
            sitsAtFirstLine: false)
        #expect(roomy == 85)
    }

    // MARK: The test screen

    #if DEBUG
    @Test func theTestWindowKeepsTheScreensShape() {
        // An iPhone SE asked for 320 points: Display Zoom's 320 x 568
        // within a point.
        let size = TestScreenSize.windowSize(screen: CGSize(width: 375, height: 667), width: 320, height: nil)
        #expect(size.width == 320)
        #expect(abs(size.height - 568) <= 1)
        #expect(TestScreenSize.windowSize(screen: CGSize(width: 375, height: 667), width: 320, height: 568).height == 568)
        // Never larger than the screen.
        #expect(TestScreenSize.windowSize(screen: CGSize(width: 375, height: 667), width: 400, height: nil)
                == CGSize(width: 375, height: 667))
    }
    #endif
}
