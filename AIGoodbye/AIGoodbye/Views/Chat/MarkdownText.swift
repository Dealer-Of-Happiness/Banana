//
//  MarkdownText.swift
//  AIGoodbye
//
//  The Markdown renderer for answers. Handles the formatting small models
//  actually produce: bold, italic, inline code, links, bullet and numbered
//  lists (nested, with hanging indents), headings, block quotes, tables,
//  rules and fenced code blocks. Self-contained, no third-party
//  dependencies. The parser is in MarkdownBlocks.swift, the table's view
//  in MarkdownTableView.swift.
//

import SwiftUI

/// Small memo cache for parsed Markdown, keyed by the exact source text.
///
/// A streaming answer produces a new, slightly longer string dozens of times
/// a second; without this, each one re-parses everything before it.
@MainActor
final class MarkdownCache {
    static let shared = MarkdownCache()

    private var blockCache: [String: [MarkdownText.Block]] = [:]
    private var inlineCache: [String: AttributedString] = [:]
    private var blockOrder: [String] = []
    private var inlineOrder: [String] = []
    /// Whole messages.
    private let blockLimit = 60
    /// Paragraphs, list items and table cells. Generous because a
    /// streaming answer adds a new key for its growing last paragraph on
    /// every redraw; with room for only 60, those pushed out the
    /// paragraphs of the answers on screen, and every redraw parsed them
    /// again. A table is a key for each cell.
    private let inlineLimit = 600

    func blocks(for content: String) -> [MarkdownText.Block] {
        if let cached = blockCache[content] { return cached }
        let parsed = MarkdownText.parseBlocks(content)
        blockCache[content] = parsed
        blockOrder.append(content)
        trim(&blockOrder, to: blockLimit) { self.blockCache[$0] = nil }
        return parsed
    }

    func attributed(for text: String) -> AttributedString {
        if let cached = inlineCache[text] { return cached }
        let parsed = MarkdownText.parseInline(text)
        inlineCache[text] = parsed
        inlineOrder.append(text)
        trim(&inlineOrder, to: inlineLimit) { self.inlineCache[$0] = nil }
        return parsed
    }

    /// `text` as it reads, without its inline Markdown.
    func plain(_ text: String) -> String {
        String(attributed(for: text).characters)
    }

    private func trim(_ order: inout [String], to limit: Int, remove: (String) -> Void) {
        guard order.count > limit else { return }
        let excess = order.count - limit
        order.prefix(excess).forEach(remove)
        order.removeFirst(excess)
    }
}

struct MarkdownText: View {
    let content: String

    /// Parsing is done once per distinct string and cached. `blocks` used to
    /// be a computed property read from `body`, so a streaming answer
    /// re-parsed the entire accumulated text - regex and Markdown parsing -
    /// on every single token. That is quadratic in the answer length and is
    /// the main reason streaming felt slow on older devices.
    private var blocks: [Block] { MarkdownCache.shared.blocks(for: content) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .text(let text):
                    Text(MarkdownCache.shared.attributed(for: text))
                        .textSelection(.enabled)
                        // As tall as its words need at the width it is
                        // given, always: on an iPad whose chat list slid
                        // in after the first layout, lines measured for
                        // the wider column were cut with "..." in the
                        // narrower one.
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let level, let text):
                    Text(MarkdownCache.shared.attributed(for: text))
                        .font(level <= 2 ? DS.TextRole.sectionTitle.font : DS.TextRole.bodyStrong.font)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        // A heading belongs to what follows it: more room
                        // above it than below, except at the top of an answer.
                        .padding(.top, index == 0 ? 0 : DS.Space.xs)
                case .list(let items):
                    MarkdownListView(items: items)
                case .quote(let text):
                    MarkdownQuoteView(text: text)
                case .table(let table):
                    MarkdownTableView(table: table)
                case .rule:
                    Rectangle()
                        .fill(DS.Palette.separator)
                        .frame(height: 1)
                        .padding(.vertical, DS.Space.xs)
                        .accessibilityHidden(true)
                case .code(let code, let language):
                    CodeBlockView(code: code, language: language)
                }
            }
        }
    }

    // MARK: - Blocks

    /// One item of a list, with how deep it is nested.
    nonisolated struct ListItem: Equatable, Sendable {
        /// What stands in front of the item: a bullet, or "1." as written.
        var marker: String
        /// 0 for the list itself, 1 for a list inside one of its items.
        var level: Int
        var text: String
    }

    /// A table: its header cells and its rows, every row as wide as the
    /// header.
    nonisolated struct Table: Equatable, Sendable {
        nonisolated enum Alignment: Equatable, Sendable {
            case leading, center, trailing
        }

        var header: [String]
        var alignments: [Alignment]
        var rows: [[String]]
    }

    nonisolated enum Block: Equatable, Sendable {
        /// A paragraph, with inline Markdown.
        case text(String)
        /// "# Title": the level is the number of hashes.
        case heading(level: Int, text: String)
        case list([ListItem])
        /// "> quoted": the lines without their markers.
        case quote(String)
        case table(Table)
        /// "---" on a line of its own.
        case rule
        case code(String, language: String?)
    }

    nonisolated static func parseBlocks(_ content: String) -> [Block] {
        MarkdownBlocks.parse(content)
    }

    nonisolated static func parseInline(_ text: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return attributed
        }
        return AttributedString(text)
    }

    /// The answer as a reader sees it, without Markdown markers - for
    /// selecting and copying a passage out of it.
    static func plainText(_ content: String) -> String {
        let cache = MarkdownCache.shared
        return cache.blocks(for: content).map { block -> String in
            switch block {
            case .text(let text), .heading(_, let text), .quote(let text):
                return cache.plain(text)
            case .list(let items):
                return items.map { item in
                    String(repeating: "    ", count: item.level) + item.marker + " " + cache.plain(item.text)
                }
                .joined(separator: "\n")
            case .table(let table):
                // Tab-separated: pastes into Numbers or Notes as columns.
                return ([table.header] + table.rows)
                    .map { $0.map(cache.plain).joined(separator: "\t") }
                    .joined(separator: "\n")
            case .rule:
                return ""
            case .code(let code, _):
                return code
            }
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }
}

// MARK: - Lists

/// A list as rows: the marker in a column of its own, so that a wrapped
/// line continues under the text and not under the bullet.
private struct MarkdownListView: View {
    let items: [MarkdownText.ListItem]

    /// The widest marker at each level, drawn hidden in every row of that
    /// level to size the marker column: "9." and "10." then end at the
    /// same edge, at any text size.
    private var widestMarker: [Int: String] {
        var widest: [Int: String] = [:]
        for item in items where item.marker.count > (widest[item.level]?.count ?? 0) {
            widest[item.level] = item.marker
        }
        return widest
    }

    var body: some View {
        let widest = widestMarker
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Text(verbatim: widest[item.level] ?? item.marker)
                        .monospacedDigit()
                        .hidden()
                        .overlay(alignment: .trailing) {
                            Text(verbatim: item.marker)
                                .monospacedDigit()
                                .foregroundStyle(DS.Palette.textSecondary)
                        }
                    Text(MarkdownCache.shared.attributed(for: item.text))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, CGFloat(item.level) * DS.Space.l)
                // One element for an item, its number read with it. A
                // bullet is not read out: "bullet, Cook" on every line is
                // noise, and the pause between elements says "next item".
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: Self.spoken(item)))
            }
        }
    }

    static func spoken(_ item: MarkdownText.ListItem) -> String {
        let text = MarkdownCache.shared.plain(item.text)
        return item.marker.first?.isNumber == true ? item.marker + " " + text : text
    }
}

// MARK: - Quotes

/// A block quote: the quoted lines beside a bar, in the secondary colour.
private struct MarkdownQuoteView: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Capsule()
                .fill(DS.Palette.separator)
                .frame(width: 3)
                .accessibilityHidden(true)
            Text(MarkdownCache.shared.attributed(for: text))
                .foregroundStyle(DS.Palette.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The bar is as tall as the text, not as tall as it is allowed.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Code Block

private struct CodeBlockView: View {
    let code: String
    let language: String?

    /// Shows "Copied" for a moment after a tap; copying used to give no sign.
    @State private var copied = false
    /// Same key as `SettingsManager.hapticFeedbackEnabled`.
    @AppStorage("haptic_feedback") private var hapticsEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.Space.s) {
                Group {
                    if let language {
                        Text(verbatim: language)
                    } else {
                        Text("Code")
                    }
                }
                .dsText(.meta)
                .fontWeight(.medium)
                Spacer(minLength: 0)
                Button {
                    UIPasteboard.general.string = code
                    if hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    copied = true
                    ChatViewModel.announce(L10n.text("Copied"))
                } label: {
                    HStack(spacing: DS.Space.xs) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        if copied {
                            Text("Copied")
                        }
                    }
                    .font(DS.TextRole.support.font)
                    .foregroundStyle(DS.Palette.accent)
                    // A full 44 x 44 target (it was 44 x 32).
                    .dsTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? Text("Copied") : Text("Copy code"))
                // Keyed, so a second tap restarts the 1.5 s rather than
                // inheriting the first one's timer.
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            }
            .padding(.leading, DS.Space.m)
            .background(DS.Palette.surface)

            ScrollView(.horizontal, showsIndicators: false) {
                // The code role (callout), never caption: 12 pt code under
                // 17 pt prose was the hardest text in the app to read.
                // Scales with Dynamic Type.
                Text(code)
                    .dsText(.code)
                    .textSelection(.enabled)
                    .padding(DS.Space.m)
            }
        }
        .background(DS.Palette.surfaceInset)
        .clipShape(DS.shape(DS.Radius.small))
        .overlay(
            DS.shape(DS.Radius.small)
                .stroke(DS.Palette.separator, lineWidth: 0.5)
        )
    }
}

#Preview {
    ScrollView {
        MarkdownText(content: """
        Here is **bold**, *italic*, and `inline code`.

        # A header
        - First bullet, long enough to wrap onto a second line so the hanging indent shows
          - A nested bullet
        - Second bullet with **bold**

        1. Numbered item
        2. Another item

        > A quoted line,
        > and a second one.

        | Plan | Price | Storage |
        |------|------:|---------|
        | Basic | 4 euros | 50 GB |
        | Family | 10 euros | 2 TB |

        ```swift
        let greeting = "Hello"
        print(greeting)
        ```

        And a [link](https://aigoodbye.ai).
        """)
        .padding(DS.Space.l)
    }
}
