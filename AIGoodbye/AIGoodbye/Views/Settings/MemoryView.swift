//
//  MemoryView.swift
//  AIGoodbye
//
//  What the AI remembers about you - stored only on this device, and fully
//  under your control.
//
//  Everything the model can be told from memory is on this screen and
//  nowhere else: the notes for every chat by what they are about, each
//  project's notes under the project's name, where every note came from
//  and when a chat last read it. Each can be changed, pinned or deleted,
//  and a deletion can be taken back for a few seconds.
//

import SwiftUI

struct MemoryView: View {
    /// The switches that decide what this screen may say about where
    /// data is kept (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @ObservedObject private var store = MemoryStore.shared
    /// The same object as `appState.settings`, observed here so that the
    /// two memory settings redraw when they change.
    @ObservedObject private var settings = EngineHost.shared.settings
    @EnvironmentObject var appState: AppState

    @State private var newFact = ""
    @State private var query = ""
    @State private var editing: MemoryFact?
    @State private var notice: MemoryNotice?
    @State private var showDeleteAll = false

    /// The projects, in the menu's order: headings for their notes, and
    /// the places a note can be moved to.
    private var projects: [(id: UUID, name: String)] {
        appState.conversationManager.folders.map { (id: $0.id, name: $0.name) }
    }

    private var sections: [MemoryList.Section] {
        MemoryList.sections(of: store.facts, query: query, projects: projects, unnamedProject: L10n.text("Project"))
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The sections as the screen shows them: categories with a single
    /// note stand together at the top, each with its category on the row.
    private var layout: MemoryScreenLayout.Layout {
        MemoryScreenLayout.layout(sections)
    }

    /// Things worth remembering, to tap: they go into the field, where
    /// they are meant to be changed into what is true.
    private static var examples: [String] {
        [
            L10n.text("I am vegetarian"),
            L10n.text("My daughter is called Mara"),
            L10n.text("I prefer short answers")
        ]
    }

    var body: some View {
        List {
            if !isSearching {
                settingsSection
                addSection
            }

            if store.facts.isEmpty {
                emptySection
            } else if sections.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                if !layout.loose.isEmpty {
                    Section {
                        ForEach(layout.loose) { fact in
                            row(for: fact, showsCategory: true)
                        }
                    }
                }
                ForEach(layout.sections) { section in
                    Section {
                        ForEach(section.facts) { fact in
                            row(for: fact, showsCategory: false)
                        }
                    } header: {
                        header(for: section)
                    }
                }
            }

            if !store.facts.isEmpty, !isSearching {
                Section {
                    Button(role: .destructive) {
                        showDeleteAll = true
                    } label: {
                        DSSettingsRow("Forget Everything", systemImage: "trash", tint: .danger)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Memory")
        .dsFittedBarTitle("Memory")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        // A search field only when there is enough to search: over three
        // notes, or over none, it was a bar floating across the list for
        // nothing.
        .modifier(SearchableWhen(
            isOn: store.facts.count > MemoryScreenLayout.searchThreshold || isSearching,
            text: $query))
        .safeAreaInset(edge: .bottom) {
            MemoryNoticeBar(notice: $notice) { restored in
                store.restore(restored)
                appState.engine.resetSessions()
            }
        }
        .sheet(item: $editing) { fact in
            MemoryFactEditor(fact: fact, projects: projects) { draft in
                store.apply(draft, to: fact)
                appState.engine.resetSessions()
            } onDelete: {
                delete([fact])
            }
        }
        .alert("Forget everything?", isPresented: $showDeleteAll) {
            Button("Forget Everything", role: .destructive) {
                let all = store.facts
                store.deleteAll()
                notice = .deleted(all)
                appState.engine.resetSessions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every note will be deleted from this device: the ones for all chats and the ones of every project.")
        }
    }

    // MARK: - Sections

    /// The three switches, each with what it does under its own title.
    /// They shared a footer of six lines, which had to say which of the
    /// three each sentence was about.
    private var settingsSection: some View {
        Section {
            SettingsSwitchRow(
                "Remember Things About Me",
                systemImage: "brain.head.profile",
                tint: .accent,
                detail: Text(verbatim: ScreenTruth.memory(truth)),
                isOn: $store.isEnabled
            )
            .onChange(of: store.isEnabled) { _, _ in
                appState.engine.resetSessions()
            }

            Picker(selection: $settings.memorySuggestions) {
                Text("Ask first").tag(SettingsManager.MemorySuggestions.ask)
                Text("Automatically").tag(SettingsManager.MemorySuggestions.automatic)
                Text("Never").tag(SettingsManager.MemorySuggestions.never)
            } label: {
                DSSettingsRow("Save What I Mention", systemImage: "text.badge.plus", tint: .neutral)
            }
            .disabled(!store.isEnabled)

            // Until the user decides, the model does: on for every model
            // but the smallest (`SettingsManager.usesEarlierChats(with:)`).
            SettingsSwitchRow(
                "Use Earlier Chats",
                systemImage: "clock.arrow.circlepath",
                detail: Text("The AI can also use what was said in your other chats when it fits the question."),
                isOn: Binding(
                    get: { settings.useEarlierChats ?? true },
                    set: { settings.useEarlierChats = $0 }
                )
            )
            .onChange(of: settings.useEarlierChats) { _, _ in
                appState.engine.resetSessions()
            }
        }
    }

    private var addSection: some View {
        Section {
            MemoryAddField(
                placeholder: L10n.text("Add something to remember..."),
                text: $newFact,
                onAdd: add
            )
        } footer: {
            Text("Tip: in any chat you can also write \"Remember that ...\" and it will be saved here.")
                .dsText(.support)
        }
    }

    /// Nothing saved yet: say what is worth saving, with examples to tap.
    @ViewBuilder
    private var emptySection: some View {
        Section {
            DSEmptyState(
                systemImage: "brain.head.profile",
                title: "Nothing remembered yet",
                message: "Worth remembering is what stays true and what you would otherwise repeat in every chat: who you are, what you like, the people you talk about."
            )
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }

        Section {
            ForEach(Self.examples, id: \.self) { example in
                Button {
                    newFact = example
                } label: {
                    DSSettingsRow(title: Text(verbatim: example), systemImage: "plus")
                }
                .accessibilityHint(Text("Puts this example into the field above"))
            }
        } header: {
            Text("For Example")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Tap an example and change it to what is true for you. Leave out passwords and card or account numbers.")
                .dsText(.support)
        }
    }

    private func row(for fact: MemoryFact, showsCategory: Bool) -> some View {
        MemoryFactRow(
            fact: fact,
            onEdit: { editing = fact },
            onTogglePin: { togglePin(fact) },
            onDelete: { delete([fact]) },
            showsCategory: showsCategory
        )
    }

    @ViewBuilder
    private func header(for section: MemoryList.Section) -> some View {
        switch section.kind {
        case .category:
            Text(verbatim: section.title)
                .foregroundStyle(DS.Palette.textSecondary)
        case .project:
            // The project's own name, as typed: not a heading to translate
            // or put in capitals.
            Label {
                Text(verbatim: section.title)
                    .foregroundStyle(DS.Palette.textSecondary)
            } icon: {
                Image(systemName: "folder")
                    .foregroundStyle(DS.Palette.project)
            }
                .textCase(nil)
                .accessibilityLabel(Text("Project: \(section.title)"))
        }
    }

    // MARK: - Actions

    private func add() {
        let outcome = store.remember(newFact)
        guard outcome != .rejected else { return }
        newFact = ""
        notice = MemoryNotice.saved(outcome)
        appState.engine.resetSessions()
    }

    private func togglePin(_ fact: MemoryFact) {
        store.setPinned(!fact.isPinned, for: fact)
        appState.engine.resetSessions()
    }

    private func delete(_ facts: [MemoryFact]) {
        facts.forEach(store.delete)
        notice = .deleted(facts)
        appState.engine.resetSessions()
    }
}

// MARK: - Layout

/// How the Memory screen arranges `MemoryList`'s sections. Pure, so the
/// rule can be tested without a screen.
nonisolated enum MemoryScreenLayout {

    /// A search field appears above this many notes: fewer are all on
    /// screen at once.
    static let searchThreshold = 8

    struct Layout: Equatable {
        /// Notes for every chat whose category holds nothing else, in the
        /// categories' order. Shown first, without headings, each with its
        /// category on the row.
        var loose: [MemoryFact]
        /// Categories with more than one note, then the projects.
        var sections: [MemoryList.Section]
    }

    /// A category gets a heading of its own only when it holds more than
    /// one note. With one note per category, as most people have at
    /// first, the screen was a column of headings ("About me", "Work",
    /// "Other") with a single card under each. A project's notes always
    /// keep the project's name over them, however few: the name says
    /// where they apply.
    static func layout(_ sections: [MemoryList.Section]) -> Layout {
        var loose: [MemoryFact] = []
        var kept: [MemoryList.Section] = []
        for section in sections {
            if case .category = section.kind, section.facts.count == 1 {
                loose.append(contentsOf: section.facts)
            } else {
                kept.append(section)
            }
        }
        // One loose note under headed groups would be the odd one out
        // without anything gained; alone, or with others, it stands first.
        return Layout(loose: loose, sections: kept)
    }
}

/// `.searchable` only while it is wanted: the modifier has no switch of
/// its own, and the field cannot be taken away while a search is typed
/// into it.
///
/// Under the title, not where the system would put it by itself: on an
/// iPhone that is a field floating over the bottom of the list, white on
/// the notes' white cards, which read as a field lying across a note and
/// hiding its second line (seen in the German, Japanese, Russian and
/// Greek pictures, where the rows are tallest). The bottom of this screen
/// also belongs to the notice that a note was saved or deleted
/// (`MemoryNoticeBar`).
private struct SearchableWhen: ViewModifier {
    let isOn: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isOn {
            content.searchable(
                text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search notes"))
        } else {
            content
        }
    }
}
