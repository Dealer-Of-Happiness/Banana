//
//  ChatSearchView.swift
//  AIGoodbye
//
//  Search every conversation and message, entirely on device.
//

import SwiftUI
import SwiftData

struct ChatSearchView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// Results are computed in a debounced task, not in `body`. As a computed
    /// property this scanned every message of every conversation TWICE per
    /// keystroke (once for `isEmpty`, once for the List), on the main thread,
    /// faulting the whole store into memory each time.
    @State private var hits: [Hit] = []
    @State private var isSearching = false
    /// Made on first use and kept while the sheet is open, so each
    /// keystroke reuses one background context.
    @State private var cachedIndex: ChatSearchIndex?

    private struct Hit: Identifiable {
        let id: UUID
        let conversation: Conversation
        /// The chat's title, with the words searched for marked when the
        /// match is there.
        let title: AttributedString
        /// The passage around the match, with the words searched for
        /// marked; the chat's preview for a match in the title.
        let snippet: AttributedString
        let isTitleMatch: Bool
    }

    var body: some View {
        NavigationStack {
            Group {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    // In the middle of the sheet where it fits; where it
                    // does not (the largest text sizes on a small phone)
                    // it scrolls. Squeezed into the height it had, the
                    // title was cut to "Search you...".
                    ViewThatFits(in: .vertical) {
                        startState
                            .frame(maxHeight: .infinity)
                        ScrollView {
                            startState
                        }
                    }
                } else if hits.isEmpty {
                    if isSearching {
                        ProgressView()
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    List(hits) { hit in
                        Button {
                            appState.currentConversation = hit.conversation
                            // Close the side menu too, or the user lands back
                            // on the drawer with their chat hidden behind it.
                            appState.showSideMenu = false
                            dismiss()
                        } label: {
                            resultRow(hit)
                        }
                        .buttonStyle(.dsRow)
                        .macHover(cornerRadius: DS.Radius.control)
                        // The row brings its own padding; with the list's
                        // on top the text would start 28 pt in.
                        .listRowInsets(EdgeInsets(
                            top: 0, leading: DS.Space.xs, bottom: 0, trailing: DS.Space.xs
                        ))
                        .accessibilityLabel(Text(spokenLabel(for: hit)))
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Search")
            .dsFittedBarTitle("Search")
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar(DS.Palette.background)
            .navigationBarTitleDisplayMode(.inline)
            // `.automatic`, not pinned to the navigation bar drawer: on
            // iPhone Duo the bar can be vertical, and the system places the
            // field where it fits.
            .searchable(text: $query, placement: .automatic, prompt: Text("Search chats"))
            .toolbar {
                // Nothing is confirmed here, so no checkmark: the sheet
                // only shows, and is left with the close button.
                DSCloseToolbarItem { dismiss() }
            }
            .task(id: query) {
                let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !needle.isEmpty else {
                    hits = []
                    isSearching = false
                    return
                }
                isSearching = true
                // Let typing settle before scanning everything.
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
                let found = await search(needle)
                // A newer keystroke owns the results now.
                guard !Task.isCancelled else { return }
                hits = found
                isSearching = false
            }
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        #if DEBUG
        .onAppear {
            // For the design pictures: the sheet opens with a search made.
            if let word = ProcessInfo.processInfo.environment["AIG_SEARCH_QUERY"], query.isEmpty {
                query = word
            }
        }
        #endif
    }

    private var startState: some View {
        DSEmptyState(
            systemImage: "magnifyingglass",
            title: "Search your chats",
            message: "Find any message or chat. Nothing is sent anywhere."
        )
    }

    /// One result, in the type of every other list of chats: the title,
    /// the passage with the match marked, when the chat was last active,
    /// and under them the project it is filed in. (The passage used to be
    /// caption type, and nothing said where in it the match was.)
    private func resultRow(_ hit: Hit) -> some View {
        DSListRow(
            title: Text(hit.title),
            subtitle: Text(hit.snippet),
            meta: Text(hit.conversation.updatedAt.aigRelative())
        )
        // Which project the chat is filed in: two chats called "Budget"
        // are told apart by it.
        .footnote(projectName(of: hit.conversation).map { name in
            let folder = Text(Image(systemName: "folder.fill")).foregroundStyle(DS.Palette.project)
            return Text("\(folder) \(Text(verbatim: name))")
        })
    }

    /// What VoiceOver says for a result. Written out, so that the project
    /// is announced as one ("Project: Travel") and not as a folder symbol.
    private func spokenLabel(for hit: Hit) -> String {
        var parts = [hit.conversation.displayTitle, String(hit.snippet.characters)]
        if let project = projectName(of: hit.conversation) {
            parts.append(L10n.text("Project: \(project)"))
        }
        parts.append(hit.conversation.updatedAt.aigRelative())
        return parts.joined(separator: ", ")
    }

    private func projectName(of conversation: Conversation) -> String? {
        guard let folderId = conversation.folderId else { return nil }
        return appState.conversationManager.folders.first { $0.id == folderId }?.name
    }

    /// The matching itself runs in SQLite on a background context
    /// (ChatSearchIndex): building plain copies of every message on the
    /// main actor first - the previous approach - loaded the whole store
    /// into memory on each keystroke and was the slow part. Only the ids
    /// of the hits come back here, to be matched to the list's objects.
    private func search(_ needle: String) async -> [Hit] {
        let manager = appState.conversationManager
        guard let container = manager.modelContainer else { return [] }
        let searchIndex = await makeSearchIndex(for: container)

        // Built here, not in the actor: the key paths belong to the models'
        // own isolation. `localizedStandardContains` is what the Search
        // field in Files and Mail does - case and diacritic insensitive.
        let titles = FetchDescriptor<Conversation>(
            predicate: #Predicate<Conversation> { $0.title.localizedStandardContains(needle) }
        )
        var messages = FetchDescriptor<Message>(
            predicate: #Predicate<Message> { $0.content.localizedStandardContains(needle) },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        // Enough for any realistic history; one chat with thousands of
        // matches must not hold every other chat's hit hostage.
        messages.fetchLimit = 2_000

        let found = await searchIndex.search(needle: needle, titles: titles, messages: messages)
        let byConversation = Dictionary(found.map { ($0.conversationID, $0) }, uniquingKeysWith: { first, _ in first })
        // Back to the main context's objects, in the list's own order (most
        // recent first), as before.
        return manager.conversations.compactMap { conversation in
            // feat/chat-ui: a private chat is never found by search.
            guard !conversation.isIncognito,
                  let match = byConversation[conversation.persistentModelID] else { return nil }
            return Hit(
                id: conversation.id,
                conversation: conversation,
                title: Self.marked(conversation.displayTitle, matching: needle, inTitle: true),
                snippet: Self.marked(match.snippet ?? conversation.previewText, matching: needle),
                isTitleMatch: match.snippet == nil
            )
        }
    }

    /// The background index, created off the main thread: a ModelActor's
    /// context made on the main thread can end up running its work there,
    /// which is the very thing this is for avoiding.
    private func makeSearchIndex(for container: ModelContainer) async -> ChatSearchIndex {
        if let cachedIndex { return cachedIndex }
        let created = await Task.detached(priority: .userInitiated) {
            ChatSearchIndex(modelContainer: container)
        }.value
        cachedIndex = created
        return created
    }

    /// The text with every occurrence of the words searched for marked,
    /// so the eye lands on the match and not at the start of the line: in
    /// a passage (grey, regular) in the primary colour and semibold; in a
    /// title, which is that already, in the accent. Found the way the
    /// search finds them: whatever the case, with or without accents.
    nonisolated static func marked(_ text: String, matching needle: String, inTitle: Bool = false) -> AttributedString {
        var marked = AttributedString(text)
        guard !needle.isEmpty else { return marked }
        var searchFrom = text.startIndex
        while searchFrom < text.endIndex,
              let found = text.range(
                of: needle,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: searchFrom..<text.endIndex
              ) {
            if let lower = AttributedString.Index(found.lowerBound, within: marked),
               let upper = AttributedString.Index(found.upperBound, within: marked) {
                if inTitle {
                    marked[lower..<upper].foregroundColor = DS.Palette.accent
                } else {
                    marked[lower..<upper].foregroundColor = DS.Palette.textPrimary
                    marked[lower..<upper].font = DS.TextRole.detail.font.weight(.semibold)
                }
            }
            // An empty match cannot happen for a non-empty needle, but a
            // loop that does not advance must not be possible either.
            searchFrom = found.isEmpty ? text.index(after: found.lowerBound) : found.upperBound
        }
        return marked
    }

    /// A short window of text around the match, so the user sees context.
    /// Searches the ORIGINAL string: indices from `lowercased()` belong to a
    /// different string and can trap on characters whose case mapping
    /// changes length.
    nonisolated static func excerpt(of text: String, around needle: String, window: Int = 70) -> String {
        guard let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return String(text.prefix(120))
        }
        let start = text.index(range.lowerBound, offsetBy: -window, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: window, limitedBy: text.endIndex) ?? text.endIndex
        var snippet = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        if start > text.startIndex { snippet = "..." + snippet }
        if end < text.endIndex { snippet += "..." }
        return snippet
    }
}

// MARK: - Background search

/// One search result as plain values. Model objects belong to the context
/// that fetched them and never cross to the main actor.
nonisolated struct ChatSearchMatch: Sendable {
    let conversationID: PersistentIdentifier
    /// Text around the first match in a message; nil for a title match
    /// (the row shows the chat's preview instead).
    let snippet: String?
}

/// Runs chat search on its own context over the app's store, so SQLite
/// does the matching and only hits are ever loaded.
@ModelActor
actor ChatSearchIndex {
    func search(
        needle: String,
        titles: FetchDescriptor<Conversation>,
        messages: FetchDescriptor<Message>
    ) -> [ChatSearchMatch] {
        var results: [ChatSearchMatch] = []
        var seen = Set<PersistentIdentifier>()

        // Identifiers only: a title match needs nothing else from the row.
        if let ids = try? modelContext.fetchIdentifiers(titles) {
            for id in ids where seen.insert(id).inserted {
                results.append(ChatSearchMatch(conversationID: id, snippet: nil))
            }
        }

        guard !Task.isCancelled, let matches = try? modelContext.fetch(messages) else { return results }
        // Newest first, so each chat's snippet comes from its latest match.
        for message in matches {
            if Task.isCancelled { break }
            guard let conversationID = message.conversation?.persistentModelID,
                  seen.insert(conversationID).inserted else { continue }
            results.append(ChatSearchMatch(
                conversationID: conversationID,
                snippet: ChatSearchView.excerpt(of: message.content, around: needle)
            ))
        }
        return results
    }
}
