//
//  MemoryFactViews.swift
//  AIGoodbye
//
//  The pieces the Memory screen and a project's memory share: a fact's row,
//  the field that adds one, the sheet that edits one, and the bar that says
//  what just happened and offers to undo it.
//

import SwiftUI

// MARK: - Row

/// One remembered fact: its text, where it came from and when a chat last
/// read it. Tap to edit; swipe to pin or delete.
struct MemoryFactRow: View {
    let fact: MemoryFact
    let onEdit: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void
    /// Says what the fact is filed under, as a chip on the row: for a
    /// list where facts of several categories stand together because a
    /// heading over each single one would be most of the screen.
    var showsCategory = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                // The fact is the element VoiceOver stops on, and the rest
                // of the row is its value: one stop per fact, and the text
                // stays findable under its own words (a combined element
                // would be labelled "fact, source, date"). It stays a text
                // and not a button for the same reason; a double tap still
                // opens the editor, through the row's tap, and the swipe
                // actions are offered as VoiceOver actions by the list.
                Text(verbatim: fact.text)
                    .dsText(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityValue(Text(verbatim: spokenDetails))
                    .accessibilityHint(Text("Double tap to edit"))
                Text(verbatim: MemoryList.caption(for: fact))
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                if showsCategory {
                    DSChip(title: Text(verbatim: fact.category.title))
                        .padding(.top, DS.Space.xxs)
                        .accessibilityHidden(true)
                }
            }

            Spacer(minLength: DS.Space.s)

            if fact.isPinned {
                Image(systemName: "pin.fill")
                    .font(DS.TextRole.support.font)
                    .foregroundStyle(DS.Palette.warning)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, DS.Space.xxs)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: onTogglePin) {
                if fact.isPinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            .tint(DS.Palette.warning)
        }
        .contextMenu {
            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
            }
            Button(action: onTogglePin) {
                if fact.isPinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var spokenDetails: String {
        var parts: [String] = []
        if fact.isPinned { parts.append(L10n.text("Pinned")) }
        // The chip is drawn, not spoken: its word is said here.
        if showsCategory { parts.append(fact.category.title) }
        parts.append(MemoryList.caption(for: fact).replacingOccurrences(of: " · ", with: ", "))
        return parts.joined(separator: ", ")
    }
}

// MARK: - Add field

/// A field and a button that add a fact, as the Memory screen always had.
struct MemoryAddField: View {
    let placeholder: String
    @Binding var text: String
    let onAdd: () -> Void

    private var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: DS.Space.s) {
            // The placeholder is drawn here, not by the field: a field's
            // own placeholder is one line and was cut off with "..." in
            // Russian ("Добавить заметку к этому про...") and, at the
            // large text sizes, in every language. This one wraps.
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(verbatim: placeholder)
                        .foregroundStyle(DS.Palette.textPlaceholder)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                }
                TextField("", text: $text, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($isFocused)
                    // What the placeholder said, for VoiceOver.
                    .accessibilityLabel(Text(verbatim: placeholder))
                    .accessibilityIdentifier("memory-add-field")
                    .onChange(of: text) { _, new in
                        // A fact is a sentence (`MemoryStore.maxCharacters`):
                        // stop here rather than cut it silently on saving.
                        if new.count > MemoryStore.maxCharacters {
                            text = String(new.prefix(MemoryStore.maxCharacters))
                        }
                    }
            }
            // A placeholder of two lines is taller than the empty field
            // over it: a tap on its second line starts typing too.
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            Button(action: onAdd) {
                Image(systemName: "plus")
            }
            // A disc of its own, 44 pt to hit: only it adds, not the row.
            .buttonStyle(.dsIcon(.soft))
            .disabled(isEmpty)
            .accessibilityLabel(Text("Add memory"))
        }
    }
}

// MARK: - Editor

/// Edit one fact: its words, whether every chat reads it, what it is
/// filed under and where it applies; and see where it came from.
struct MemoryFactEditor: View {

    struct Draft: Equatable {
        var text: String
        var category: MemoryFact.Category
        var isPinned: Bool
        var projectId: UUID?
    }

    let fact: MemoryFact
    /// The projects a fact can be moved to. Empty hides the choice (a
    /// project's own screen keeps its facts where they are).
    let projects: [(id: UUID, name: String)]
    let onSave: (Draft) -> Void
    let onDelete: () -> Void

    @State private var draft: Draft
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(
        fact: MemoryFact,
        projects: [(id: UUID, name: String)] = [],
        onSave: @escaping (Draft) -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.fact = fact
        self.projects = projects
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: Draft(
            text: fact.text, category: fact.category, isPinned: fact.isPinned, projectId: fact.projectId))
    }

    private var trimmed: String {
        draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.text("What should the AI remember?"), text: $draft.text, axis: .vertical)
                        .lineLimit(2...8)
                        .focused($isFocused)
                        .onChange(of: draft.text) { _, new in
                            if new.count > MemoryStore.maxCharacters {
                                draft.text = String(new.prefix(MemoryStore.maxCharacters))
                            }
                        }
                        .accessibilityIdentifier("memory-fact-text")
                } footer: {
                    if let left = MemoryList.remainingCharacters(for: draft.text) {
                        Text("\(left) characters left")
                            .dsText(.support)
                    }
                }

                Section {
                    SettingsSwitchRow(
                        "Pin",
                        systemImage: "pin",
                        detail: Text(verbatim: draft.projectId == nil
                            ? L10n.text("A pinned note is read in every chat. The others are read when they fit your question.")
                            : L10n.text("A pinned note is read in every chat of its project. The others are read when they fit your question.")),
                        isOn: $draft.isPinned
                    )
                }

                Section {
                    if draft.projectId == nil {
                        Picker("Category", selection: $draft.category) {
                            ForEach(MemoryFact.Category.allCases, id: \.self) { category in
                                Text(category.title).tag(category)
                            }
                        }
                    }
                    if !projects.isEmpty {
                        Picker("Applies in", selection: $draft.projectId) {
                            Text("Every chat").tag(UUID?.none)
                            ForEach(projects, id: \.id) { project in
                                Text(project.name).tag(UUID?.some(project.id))
                            }
                        }
                    }
                }

                Section {
                    LabeledContent("Source", value: fact.source.title)
                    LabeledContent("Added", value: fact.createdAt.aigFormatted(date: .abbreviated, time: .shortened))
                    if fact.updatedAt != fact.createdAt {
                        LabeledContent("Changed", value: fact.updatedAt.aigFormatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent(
                        "Last used in a chat",
                        value: fact.lastUsedAt?.aigFormatted(date: .abbreviated, time: .shortened) ?? L10n.text("Not used yet"))
                }

                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        DSSettingsRow("Delete", systemImage: "trash", tint: .danger)
                    }
                }
            }
            .navigationTitle("Edit Note")
            .dsFittedBarTitle("Edit Note")
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            // A sheet that edits one thing: close to cancel, Save to keep.
            .toolbar {
                DSCloseToolbarItem { dismiss() }
                DSConfirmToolbarItem("Save", isEnabled: !trimmed.isEmpty) {
                    var saved = draft
                    saved.text = trimmed
                    onSave(saved)
                    dismiss()
                }
            }
            // On a Mac a sheet does not inherit the window's control
            // styles (no effect on iOS).
            .macControlStyles()
        }
        .presentationDetents([.large])
    }
}

extension MemoryStore {
    /// Write what the editor changed, and only that: an untouched field
    /// must not bump the fact's "changed" date.
    func apply(_ draft: MemoryFactEditor.Draft, to fact: MemoryFact) {
        if draft.text != fact.text { update(fact, text: draft.text) }
        if draft.isPinned != fact.isPinned { setPinned(draft.isPinned, for: fact) }
        if draft.projectId == nil, draft.category != fact.category { setCategory(draft.category, for: fact) }
        if draft.projectId != fact.projectId { move(fact, toProject: draft.projectId) }
    }
}

// MARK: - Notice

/// What the memory list just did, for the bar at the bottom of the screen.
struct MemoryNotice: Identifiable, Equatable {
    let id = UUID()
    var text: String
    /// Facts that Undo puts back; empty when there is nothing to undo.
    var restorable: [MemoryFact] = []

    static func deleted(_ facts: [MemoryFact]) -> MemoryNotice {
        if facts.count == 1, let fact = facts.first {
            return MemoryNotice(text: L10n.text("Forgotten: \(fact.text)"), restorable: facts)
        }
        return MemoryNotice(text: L10n.text("Everything was forgotten."), restorable: facts)
    }

    /// What saving did when it was not simply "added": `MemoryStore.remember`
    /// replaces an earlier fact about the same single thing and skips one
    /// that is already there, and neither should happen without a word.
    static func saved(_ outcome: MemorySaveOutcome) -> MemoryNotice? {
        switch outcome {
        case .replaced(let previous, _):
            return MemoryNotice(text: L10n.text("This replaced an earlier note: \(previous.text)"))
        case .alreadyKnown:
            return MemoryNotice(text: L10n.text("That is already remembered."))
        case .added, .rejected:
            return nil
        }
    }
}

/// The bar itself. Goes away by itself after a few seconds, except while
/// VoiceOver is on: nobody reaches an Undo button that disappears while
/// they are still swiping toward it.
struct MemoryNoticeBar: View {
    @Binding var notice: MemoryNotice?
    let onUndo: ([MemoryFact]) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    var body: some View {
        if let notice {
            HStack(spacing: DS.Space.s) {
                Text(verbatim: notice.text)
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(room.isTight ? 6 : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !notice.restorable.isEmpty {
                    Button {
                        onUndo(notice.restorable)
                        self.notice = nil
                    } label: {
                        Text("Undo")
                    }
                    // A full touch target: the word alone is narrower.
                    .buttonStyle(.dsQuiet)
                }

                Button {
                    self.notice = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(DS.TextRole.support.font.weight(DS.Symbol.accessory))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .dsTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Dismiss"))
            }
            .padding(.leading, DS.Space.l)
            .padding(.trailing, DS.Space.xs)
            .padding(.vertical, DS.Space.xs)
            // It floats over the list, which scrolls under it: glass,
            // like the app's other floating controls.
            .dsGlass(in: DS.shape(DS.Radius.card))
            .dsReadableWidth()
            .dsScreenMargin()
            .padding(.bottom, DS.Space.s)
            .task(id: notice.id) {
                UIAccessibility.post(notification: .announcement, argument: notice.text)
                guard !UIAccessibility.isVoiceOverRunning else { return }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled else { return }
                self.notice = nil
            }
        }
    }
}
