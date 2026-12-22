//
//  MarkdownBlocksTests.swift
//  AIGoodbyeTests
//
//  What `MarkdownBlocks` makes of the Markdown small models write: lists
//  with nesting, headings, quotes, tables (finished and half-written),
//  rules and code, and that a document's escaped text stays text.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct MarkdownBlocksTests {
    typealias Block = MarkdownText.Block
    typealias Item = MarkdownText.ListItem

    private func parse(_ text: String) -> [Block] { MarkdownBlocks.parse(text) }

    // MARK: - Paragraphs and headings

    @Test func aBlankLineEndsAParagraph() {
        #expect(parse("One line\nand its second.\n\nAnother paragraph.") == [
            .text("One line\nand its second."), .text("Another paragraph.")
        ])
    }

    @Test func headingsCarryTheirLevelAndLoseTheirHashes() {
        #expect(parse("# Plan\n## Cook ##\n#### Deep") == [
            .heading(level: 1, text: "Plan"), .heading(level: 2, text: "Cook"), .heading(level: 4, text: "Deep")
        ])
        // No space after the hashes, or nothing after them: not a heading.
        #expect(parse("#hashtag") == [.text("#hashtag")])
        #expect(parse("\\# Titel") == [.text("\\# Titel")])
    }

    // MARK: - Lists

    @Test func bulletsAndNumbersAreItemsWithTheirMarkers() {
        #expect(parse("- First\n* Second\n+ Third") == [.list([
            Item(marker: "\u{2022}", level: 0, text: "First"),
            Item(marker: "\u{2022}", level: 0, text: "Second"),
            Item(marker: "\u{2022}", level: 0, text: "Third")
        ])])
        #expect(parse("1. Give notice\n2) Book the van\n10. Register") == [.list([
            Item(marker: "1.", level: 0, text: "Give notice"),
            Item(marker: "2.", level: 0, text: "Book the van"),
            Item(marker: "10.", level: 0, text: "Register")
        ])])
    }

    @Test func anIndentedItemIsNestedHoweverFarItIsIndented() {
        for indent in ["  ", "   ", "    ", "\t"] {
            let blocks = parse("- Cook\n\(indent)- Shakshuka\n\(indent)- Tea\n- Read")
            #expect(blocks == [.list([
                Item(marker: "\u{2022}", level: 0, text: "Cook"),
                Item(marker: "\u{25E6}", level: 1, text: "Shakshuka"),
                Item(marker: "\u{25E6}", level: 1, text: "Tea"),
                Item(marker: "\u{2022}", level: 0, text: "Read")
            ])], "indent \(indent.count)")
        }
    }

    @Test func anIndentedLineContinuesItsItemAndAPlainLineEndsTheList() {
        #expect(parse("- One short story,\n  under twenty pages\n**Self-care**\n- A walk") == [
            .list([Item(marker: "\u{2022}", level: 0, text: "One short story,\nunder twenty pages")]),
            .text("**Self-care**"),
            .list([Item(marker: "\u{2022}", level: 0, text: "A walk")])
        ])
    }

    @Test func itemsWithBlankLinesBetweenThemAreOneList() {
        #expect(parse("1. Give notice\n\n2. Book the van\n\n3. Register") == [.list([
            Item(marker: "1.", level: 0, text: "Give notice"),
            Item(marker: "2.", level: 0, text: "Book the van"),
            Item(marker: "3.", level: 0, text: "Register")
        ])])
        // A paragraph between two lists keeps them apart.
        #expect(parse("- A\n\nThen:\n\n- B").count == 3)
    }

    @Test func boldTextAndNumbersWithoutASpaceAreNotItems() {
        #expect(parse("**Cook** something") == [.text("**Cook** something")])
        #expect(parse("3.14 is pi") == [.text("3.14 is pi")])
        #expect(parse("-5 degrees") == [.text("-5 degrees")])
    }

    // MARK: - Quotes and rules

    @Test func quotedLinesAreOneQuoteWithoutTheirMarkers() {
        #expect(parse("> The tenancy begins on 1 March 2027\n>and ends in 2029.\nSo it says.") == [
            .quote("The tenancy begins on 1 March 2027\nand ends in 2029."), .text("So it says.")
        ])
        // Escaped, as in a document's text: not a quote.
        #expect(parse("\\> not a quote") == [.text("\\> not a quote")])
    }

    @Test func aLineOfDashesIsARuleNotAList() {
        #expect(parse("Above\n\n---\n\nBelow") == [.text("Above"), .rule, .text("Below")])
        #expect(parse("* * *") == [.rule])
        #expect(parse("--") == [.text("--")])
    }

    // MARK: - Tables

    @Test func aTableHasItsHeaderAlignmentsAndRows() {
        let source = """
        | Plan | Price | Storage |
        |:-----|------:|:-------:|
        | Basic | 4 euros | 50 GB |
        | Family | 10 euros | 2 TB |
        """
        #expect(parse(source) == [.table(MarkdownText.Table(
            header: ["Plan", "Price", "Storage"],
            alignments: [.leading, .trailing, .center],
            rows: [["Basic", "4 euros", "50 GB"], ["Family", "10 euros", "2 TB"]]))])
    }

    @Test func aTableWithoutOuterBarsAndWithUnevenRowsIsStillATable() {
        let source = "Plan | Price\n--- | ---\nBasic | 4 euros | extra\nFamily"
        let blocks = parse(source)
        // "Family" has no bar: it is the paragraph after the table.
        #expect(blocks == [
            .table(MarkdownText.Table(
                header: ["Plan", "Price"], alignments: [.leading, .leading], rows: [["Basic", "4 euros"]])),
            .text("Family")
        ])
        #expect(parse("| Plan | Price |\n|---|---|\n| Basic |") == [.table(MarkdownText.Table(
            header: ["Plan", "Price"], alignments: [.leading, .leading], rows: [["Basic", ""]]))])
    }

    @Test func aTableStillBeingWrittenIsTextUntilItsSecondLineIsThere() {
        #expect(parse("| Plan | Price |") == [.text("| Plan | Price |")])
        #expect(parse("| Plan | Price |\n|---") == [.table(MarkdownText.Table(
            header: ["Plan", "Price"], alignments: [.leading, .leading], rows: []))])
    }

    @Test func anEscapedBarIsPartOfACellAndOfADocumentsText() {
        #expect(MarkdownBlocks.cells(of: "| a \\| b | c |") == ["a \\| b", "c"])
        // `TurnContext.escapingMarkdown` escapes every bar of a document.
        let escaped = TurnContext.escapingMarkdown("Name | Amount\n---|---\nRent | 890")
        #expect(parse(escaped).allSatisfy { if case .table = $0 { return false } else { return true } })
        #expect(MarkdownText.plainText(escaped).contains("Name | Amount"))
    }

    // MARK: - Code

    @Test func fencedCodeKeepsItsLinesAndItsLanguageEvenUnclosed() {
        #expect(parse("Here:\n```swift\nlet a = 1\n  - not a list\n```\nDone.") == [
            .text("Here:"), .code("let a = 1\n  - not a list", language: "swift"), .text("Done.")
        ])
        #expect(parse("```\nprint(1)") == [.code("print(1)", language: nil)])
    }

    // MARK: - As plain text

    @Test func plainTextReadsAsTheAnswerDoes() {
        let source = "# Plan\n\n1. **Cook** shakshuka\n2. Read\n\n| Plan | Price |\n|---|---|\n| Basic | 4 euros |\n\n> Quoted"
        #expect(MarkdownText.plainText(source) == "Plan\n\n1. Cook shakshuka\n2. Read\n\nPlan\tPrice\nBasic\t4 euros\n\nQuoted")
    }
}
