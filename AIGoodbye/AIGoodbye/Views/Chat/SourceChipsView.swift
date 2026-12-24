//
//  SourceChipsView.swift
//  AIGoodbye
//
//  Under an answer: one chip for each thing it rests on. A document chip
//  opens the document at the quoted passage, a web chip the page, and the
//  others (memories, the project, a calculation) the note that was used.
//

import SwiftUI
import UIKit
import SafariServices

// MARK: - Chips

struct SourceChipsRow: View {
    let chips: [SourceChip]
    /// A chip was tapped. The row keeps no state and presents nothing
    /// itself: what a chip opens is the screen's to present
    /// (`SourceSheet`), one sheet for the whole transcript instead of
    /// one waiting in every row.
    let onOpen: (SourceChip) -> Void

    var body: some View {
        // The row's own width, wrapping: the answer above it has the
        // transcript's full width, and so have its sources.
        ChipFlowLayout(spacing: DS.Space.s) {
            ForEach(chips) { chip in
                chipButton(chip)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sources"))
    }

    private func chipButton(_ chip: SourceChip) -> some View {
        Button {
            onOpen(chip)
        } label: {
            // The design system's chip: one line at ordinary sizes, and
            // at the accessibility sizes, where a chip has the row to
            // itself and still lost its middle ("Used...emories"), up to
            // three.
            DSChip(title: Text(verbatim: chip.title), systemImage: chip.symbol)
                // The chip is small; the place to tap is not.
                .dsTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: chip.spokenKind.isEmpty ? chip.title : chip.spokenKind + ": " + chip.title))
        .accessibilityHint(hint(for: chip))
        .accessibilityIdentifier("source-chip-" + chip.kind.rawValue)
    }

    private func hint(for chip: SourceChip) -> Text {
        switch chip.kind {
        case .memory: return Text("Shows what the app remembered for this answer")
        case .document: return Text("Opens the document at the quoted passage")
        case .web: return Text("Opens the web page")
        case .chat: return Text("Shows the earlier chat this answer used")
        default: return Text("Shows what the answer used")
        }
    }

}

/// What a tapped chip opens, with what the sheet needs besides the chip.
struct ShownSource: Identifiable {
    let id = UUID()
    let chip: SourceChip
    /// The instructions of the chat's project, for the project chip; nil
    /// when the chat has no project or it has none.
    var projectInstructions: String?
    /// The answer the chip belongs to: a calculation's chip shows it.
    var answerText = ""

    /// The page to open in the in-app browser instead of a sheet of the
    /// app's own: a web source with an http or https address, which is
    /// all the lookup ever stores.
    var webPage: URL? {
        guard case .source(let source) = chip.content, source.kind == .web, let url = source.url,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}

/// The sheet for a tapped chip: the memories, the document at its
/// passage, or the note that was used.
struct SourceSheet: View {
    let shown: ShownSource
    /// Opens an earlier chat; nil for a chat that is no longer there.
    var openChat: ((UUID) -> (() -> Void)?)?

    var body: some View {
        switch shown.chip.content {
        case .memories(let facts):
            MemoriesUsedSheet(facts: facts)
        case .source(let source) where source.kind == .document:
            DocumentPassageSheet(title: shown.chip.title, documentId: source.documentId, source: source)
        case .source(let source) where source.kind == .chat:
            EarlierChatSheet(chip: shown.chip, source: source, open: source.conversationId.flatMap { openChat?($0) })
        case .source(let source):
            SourceNoteSheet(
                chip: shown.chip, source: source,
                projectInstructions: shown.projectInstructions, answerText: shown.answerText)
        }
    }
}

/// Chips one after the other, wrapping to the next line when the row is
/// full. A chip wider than the row gets the row to itself and truncates.
struct ChipFlowLayout: Layout {
    var spacing: CGFloat = DS.Space.s
    /// Rows end at the trailing edge, for the user's side of the chat.
    var isTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, in: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: width.isFinite ? min(width, used) : used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, in: bounds.width) {
            let shift = isTrailing ? max(0, bounds.width - row.width) : 0
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + shift + item.x, y: bounds.minY + row.y),
                    proposal: ProposedViewSize(width: item.width, height: row.height))
            }
        }
    }

    private struct Row {
        var y: CGFloat
        var height: CGFloat = 0
        var width: CGFloat = 0
        var items: [(index: Int, x: CGFloat, width: CGFloat)] = []
    }

    private func arrange(_ subviews: Subviews, in width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row(y: 0)
        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let itemWidth = min(ideal.width, width)
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil))
            let x = current.items.isEmpty ? 0 : current.width + spacing
            if !current.items.isEmpty, x + itemWidth > width {
                rows.append(current)
                current = Row(y: current.y + current.height)
                current.items.append((index, 0, itemWidth))
                current.width = itemWidth
            } else {
                current.items.append((index, x, itemWidth))
                current.width = x + itemWidth
            }
            current.height = max(current.height, size.height)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Memories

/// The remembered facts an answer was given.
struct MemoriesUsedSheet: View {
    let facts: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                        Text(verbatim: fact)
                    }
                } footer: {
                    Text("The app gave the model these memories with your question. You can change or delete them under Memory in Settings.")
                }
            }
            .navigationTitle("Memories Used")
            .dsFittedBarTitle("Memories Used")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .dsHalfSheet()
        .chatSheetBackground()
        .macControlStyles()
    }
}

// MARK: - An earlier chat

/// The earlier chat an answer was given an exchange from: its name, what
/// was asked there, and the way into it. Without this an answer that
/// rests on another chat ("14:35, pier 3" in a chat that never mentioned
/// a ferry) showed no source at all.
struct EarlierChatSheet: View {
    let chip: SourceChip
    let source: SourceReference
    /// Opens the chat. Nil when it is no longer on this device.
    var open: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: DS.Space.m) {
                        DSIconTile(chip.symbol)
                        Text(verbatim: source.title.isEmpty ? L10n.text("Earlier chat") : source.title)
                            .dsText(.sectionTitle)
                    }
                    .accessibilityElement(children: .combine)
                } footer: {
                    Text("The app found this in one of your earlier chats and gave it to the model with your question. You can switch this off under Memory in Settings (Use Earlier Chats).")
                }

                if let quote = source.quote, !quote.isEmpty {
                    Section {
                        Text(verbatim: quote)
                            .textSelection(.enabled)
                    } header: {
                        Text("What Was Asked There")
                    }
                }

                Section {
                    if let open {
                        Button {
                            dismiss()
                            open()
                        } label: {
                            Label("Open Chat", systemImage: "bubble.left.and.text.bubble.right")
                        }
                        .accessibilityIdentifier("open-earlier-chat")
                    } else {
                        Text("This chat is no longer on this device.")
                            .dsText(.support)
                    }
                }
            }
            .navigationTitle("Earlier Chat")
            .dsFittedBarTitle("Earlier Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .dsHalfSheet()
        .chatSheetBackground()
        .macControlStyles()
    }
}

// MARK: - A note: project, calculation, picture, the app

/// What a source that is not a document or a web page was: the project's
/// instructions, the calculation the app did, the words it quoted.
struct SourceNoteSheet: View {
    let chip: SourceChip
    let source: SourceReference
    var projectInstructions: String?
    var answerText: String = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: DS.Space.m) {
                        DSIconTile(chip.symbol)
                        Text(verbatim: chip.title)
                            .dsText(.sectionTitle)
                    }
                    .accessibilityElement(children: .combine)
                } footer: {
                    Text(explanation)
                }

                if let note, !note.text.isEmpty {
                    Section {
                        Text(verbatim: note.text)
                            .dsText(note.isFormula ? .code : .body)
                            .textSelection(.enabled)
                    } header: {
                        Text(note.heading)
                    }
                }

                if source.kind == .tool, !result.isEmpty {
                    Section {
                        Text(verbatim: result)
                            .textSelection(.enabled)
                    } header: {
                        Text("Result")
                    }
                }

                // A web source whose address cannot be opened in the
                // browser is at least shown.
                if source.kind == .web, let url = source.url {
                    Section {
                        Text(verbatim: url.absoluteString)
                            .dsText(.support)
                            .textSelection(.enabled)
                    } header: {
                        Text("Address")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .dsHalfSheet()
        .chatSheetBackground()
        .macControlStyles()
    }

    private var title: LocalizedStringKey {
        switch source.kind {
        case .tool: return "Worked Out by the App"
        case .project: return "Project"
        default: return "Sources"
        }
    }

    private var explanation: LocalizedStringKey {
        switch source.kind {
        case .tool:
            return "The app worked this out itself, exactly. The model did not do the arithmetic."
        case .project:
            return "This chat belongs to a project. The model was given the project's instructions with your question."
        case .picture:
            return "The answer rests on the picture in this chat."
        case .web:
            return "The answer rests on this web page, which the app read with the online lookup."
        default:
            return "The answer rests on what the app knows itself, not on the model."
        }
    }

    /// The note itself and what to call it.
    private var note: (heading: LocalizedStringKey, text: String, isFormula: Bool)? {
        switch source.kind {
        case .tool:
            return source.quote.map { ("What the app read in your message", $0, true) }
        case .project:
            let text = projectInstructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : ("Instructions", text, false)
        default:
            return source.quote.map { ("Quoted", $0, false) }
        }
    }

    /// The first paragraph of the answer: the tool's sentence
    /// ("17 × 23 = 391."), without the line that says who worked it out.
    private var result: String {
        let first = answerText.components(separatedBy: "\n\n").first ?? ""
        return MarkdownText.plainText(first).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - A document at its passage

/// An attached document's stored text, opened at the passage an answer
/// quoted, with that passage highlighted. The same sheet shows a whole
/// document from its chip in a message (no passage then).
struct DocumentPassageSheet: View {
    let title: String
    let documentId: UUID?
    /// The source whose quote to show; nil to just read the document.
    var source: SourceReference?
    @Environment(\.dismiss) private var dismiss

    private enum Loaded {
        case loading
        case text(String, highlight: NSRange?)
        case missing
    }

    @State private var loaded = Loaded.loading

    var body: some View {
        NavigationStack {
            Group {
                switch loaded {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .text(let text, let highlight):
                    VStack(spacing: 0) {
                        if let banner = banner(found: highlight != nil) {
                            banner
                        }
                        PassageTextView(text: text, highlight: highlight)
                            .ignoresSafeArea(edges: .bottom)
                            .accessibilityIdentifier("document-passage-text")
                    }
                case .missing:
                    missingDocument
                }
            }
            .navigationTitle(Text(verbatim: documentTitle))
            .dsFittedBarTitle(Text(verbatim: documentTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .macControlStyles()
        .task { await load() }
    }

    private var documentTitle: String {
        let name = source?.title ?? title
        return name.isEmpty ? L10n.text("Document") : name
    }

    private var quote: String {
        source?.quote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Above the text: where the highlighted passage is, or, when the
    /// stored text no longer contains the quote, the quote itself.
    private func banner(found: Bool) -> AnyView? {
        guard source != nil else { return nil }
        if found {
            var parts: [String] = [L10n.text("The passage this answer quotes is highlighted.")]
            if let page = source?.quoteLocation?.page { parts.append(L10n.text("Page \(page)")) }
            if let section = source?.quoteLocation?.section, !section.isEmpty { parts.append(section) }
            return AnyView(
                Label {
                    Text(verbatim: parts.joined(separator: " · "))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "highlighter")
                        .foregroundStyle(DS.Palette.accent)
                }
                .dsText(.support)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.l)
                .padding(.vertical, DS.Space.m)
                .background(DS.Palette.surface)
                .accessibilityIdentifier("document-passage-found")
            )
        }
        guard !quote.isEmpty else { return nil }
        return AnyView(
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("The quoted passage could not be found in the document as it is stored now. It read:")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\u{201C}" + quote + "\u{201D}")
                    .font(DS.TextRole.support.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.m)
            .background(DS.Palette.surface)
        )
    }

    private var missingDocument: some View {
        ScrollView {
            VStack(spacing: DS.Space.m) {
                DSEmptyState(
                    systemImage: "doc.questionmark",
                    title: Text("This document is no longer on this device."),
                    message: quote.isEmpty ? nil : Text("The passage the answer quoted:"))
                if !quote.isEmpty {
                    Text(verbatim: "\u{201C}" + quote + "\u{201D}")
                        .dsText(.body)
                        .textSelection(.enabled)
                        .dsCard()
                }
            }
            .dsScreenMargin()
            .padding(.vertical, DS.Space.l)
            .dsReadableWidth()
        }
    }

    private func load() async {
        guard let documentId, let text = await DocumentIndex.shared.fullText(for: documentId) else {
            loaded = .missing
            return
        }
        let source = source
        // Looking for the quote in a long document is a few regular
        // expression passes over all of it: not on the main thread.
        let highlight = await Task.detached(priority: .userInitiated) { () -> NSRange? in
            guard let source, let range = ChatViewModel.passageRange(of: source, in: text) else { return nil }
            return NSRange(range, in: text)
        }.value
        loaded = .text(text, highlight: highlight)
    }
}

/// The document in a real text view: it scrolls a book-length text
/// without laying all of it out, and can bring one range into view.
private struct PassageTextView: UIViewRepresentable {
    let text: String
    let highlight: NSRange?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .systemBackground
        view.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        view.alwaysBounceVertical = true
        view.attributedText = attributed()
        scrollToHighlight(in: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard view.text != text else { return }
        view.attributedText = attributed()
        scrollToHighlight(in: view)
    }

    private func attributed() -> NSAttributedString {
        let string = NSMutableAttributedString(
            string: text,
            attributes: [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label])
        if let highlight, highlight.location != NSNotFound, NSMaxRange(highlight) <= string.length {
            // Yellow with the label colour on it reads in light and dark;
            // the underline keeps the passage findable with colours
            // inverted or in greyscale.
            string.addAttributes([
                .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.4),
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: UIColor.systemOrange
            ], range: highlight)
        }
        return string
    }

    /// After the first layout pass: before it the text view has no size,
    /// and a scroll asked for then goes nowhere.
    private func scrollToHighlight(in view: UITextView) {
        guard let highlight, highlight.location != NSNotFound else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard NSMaxRange(highlight) <= (view.text as NSString).length else { return }
            view.layoutIfNeeded()
            view.scrollRangeToVisible(highlight)
            // A little of what comes before the passage stays in view.
            if let start = view.position(from: view.beginningOfDocument, offset: highlight.location) {
                let top = view.caretRect(for: start).minY
                let limit = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom)
                view.setContentOffset(CGPoint(x: 0, y: min(max(0, top - 80), limit)), animated: false)
            }
        }
    }
}

// MARK: - In-app browser

/// A web source in the system's in-app browser.
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
