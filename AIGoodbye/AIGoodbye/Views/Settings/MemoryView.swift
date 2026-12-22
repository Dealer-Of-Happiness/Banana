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

    /// Things worth remembering, to tap: they go into the field, where
    /// they are meant to be changed into what is true.
    private static var examples: [String] {
        [
            L10n.text("I am vegetarian"),
            L10n.text("My daughter is called Mara"),
            L10n.text("I prefer short answers"),
            L10n.text("I work night shifts as a nurse")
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
                ForEach(sections) { section in
                    Section {
                        ForEach(section.facts) { fact in
                            MemoryFactRow(
                                fact: fact,
                                onEdit: { editing = fact },
                                onTogglePin: { togglePin(fact) },
                                onDelete: { delete([fact]) }
                            )
                        }
                    } header: {
                        header(for: section)
                    }
                }
            }

            if !store.facts.isEmpty, !isSearching {
                Section {
                    Button("Forget Everything", role: .destructive) {
                        showDeleteAll = true
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .automatic, prompt: Text("Search notes"))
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

    private var settingsSection: some View {
        Section {
            Toggle("Remember things about me", isOn: $store.isEnabled)
                .onChange(of: store.isEnabled) { _, _ in
                    appState.engine.resetSessions()
                }

            Picker("Save what I mention", selection: $settings.memorySuggestions) {
                Text("Ask first").tag(SettingsManager.MemorySuggestions.ask)
                Text("Automatically").tag(SettingsManager.MemorySuggestions.automatic)
                Text("Never").tag(SettingsManager.MemorySuggestions.never)
            }
            .disabled(!store.isEnabled)

            // Until the user decides, the model does: on for every model
            // but the smallest (`SettingsManager.usesEarlierChats(with:)`).
            Toggle("Use earlier chats", isOn: Binding(
                get: { settings.useEarlierChats ?? true },
                set: { settings.useEarlierChats = $0 }
            ))
            .onChange(of: settings.useEarlierChats) { _, _ in
                appState.engine.resetSessions()
            }
        } footer: {
            Text("When on, the AI can use the notes below, and with \"Use earlier chats\" what was said in your other chats when it fits the question. Everything is stored only on this device and is never sent anywhere.")
        }
    }

    private var addSection: some View {
        Section {
            MemoryAddField(
                placeholder: L10n.text("Add something to remember..."),
                text: $newFact,
                onAdd: add
            )
        } header: {
            Text("Add")
        } footer: {
            Text("Tip: in any chat you can also write \"Remember that ...\" and it will be saved here.")
        }
    }

    /// Nothing saved yet: say what is worth saving, with examples to tap.
    private var emptySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nothing remembered yet.")
                    .font(.headline)
                Text("Worth remembering is what stays true and what you would otherwise repeat in every chat: who you are, what you like, the people you talk about.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)

            ForEach(Self.examples, id: \.self) { example in
                Button {
                    newFact = example
                } label: {
                    Label {
                        Text(example)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                }
                .accessibilityHint(Text("Puts this example into the field above"))
            }
        } header: {
            Text("Remembered")
        } footer: {
            Text("Tap an example and change it to what is true for you. Leave out passwords and card or account numbers.")
        }
    }

    @ViewBuilder
    private func header(for section: MemoryList.Section) -> some View {
        switch section.kind {
        case .category:
            Text(section.title)
        case .project:
            // The project's own name, as typed: not a heading to translate
            // or put in capitals.
            Label(section.title, systemImage: "folder")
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
