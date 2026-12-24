//
//  PersonasView.swift
//  AIGoodbye
//
//  Choose how the AI behaves, and create your own personas.
//

import SwiftUI

struct PersonasView: View {
    @ObservedObject private var store = PersonaStore.shared
    @EnvironmentObject var appState: AppState

    @State private var editing: Persona?
    @State private var isCreating = false

    var body: some View {
        List {
            Section {
                ForEach(store.all) { persona in
                    row(for: persona)
                }
            } footer: {
                // The way to a persona's instructions is a swipe (or a
                // long press) now that the row has no pencil or info
                // button; the footer says so.
                Text(verbatim: L10n.text("A persona changes how the AI answers. Your choice applies to new messages in every chat.")
                     + " " + L10n.text("Swipe a persona to read or change its instructions."))
                    .dsText(.support)
            }
        }
        .navigationTitle("Personas")
        .dsFittedBarTitle("Personas")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create Persona", systemImage: "plus") { isCreating = true }
            }
        }
        .sheet(isPresented: $isCreating) {
            PersonaEditor(persona: Persona(name: "", instructions: "", symbol: "star")) { new in
                store.add(new)
                store.selectedId = new.id
                appState.engine.resetSessions()
            }
        }
        .sheet(item: $editing) { persona in
            PersonaEditor(persona: persona) { saved in
                if store.custom.contains(where: { $0.id == saved.id }) {
                    store.update(saved)
                } else {
                    // A copy of a built-in: new, and chosen, like a created one.
                    store.add(saved)
                    store.selectedId = saved.id
                }
                appState.engine.resetSessions()
            }
        }
    }

    /// One persona: its symbol, its name and a line that says what it
    /// does, with a checkmark on the chosen one. Tap to choose it. The
    /// row used to show two cut-off lines of the prompt ("Act as a
    /// careful writing editor. Improve clarity, flow and grammar while
    /// prese...") beside a pencil or an info button.
    private func row(for persona: Persona) -> some View {
        let selected = isSelected(persona)
        let summary = PersonaSummary.line(for: persona)
        // Built-ins open read-only: the full instructions are the only
        // way to know exactly what a persona will do, or to start a copy.
        let opensEditor = !persona.isBuiltIn || !persona.instructions.isEmpty
        return Button {
            // Tapping the General Assistant clears the persona.
            store.selectedId = (persona.instructions.isEmpty && persona.isBuiltIn) ? nil : persona.id
            appState.engine.resetSessions()
        } label: {
            HStack(spacing: DS.Space.s) {
                DSSettingsRow(
                    title: Text(verbatim: persona.name),
                    systemImage: persona.symbol,
                    tint: selected ? .accent : .neutral,
                    detail: summary.map { Text(verbatim: $0) }
                )
                DSSelectionMark(isOn: selected)
            }
            .contentShape(Rectangle())
        }
        // The checkmark is drawn, not spoken; say "selected" instead.
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !persona.isBuiltIn {
                Button(role: .destructive) {
                    store.delete(persona)
                    appState.engine.resetSessions()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            if opensEditor {
                Button {
                    editing = persona
                } label: {
                    if persona.isBuiltIn {
                        Label("View persona", systemImage: "info.circle")
                    } else {
                        Label("Edit persona", systemImage: "pencil")
                    }
                }
                .tint(DS.Palette.accentFill)
            }
        }
        .contextMenu {
            if opensEditor {
                Button {
                    editing = persona
                } label: {
                    if persona.isBuiltIn {
                        Label("View persona", systemImage: "info.circle")
                    } else {
                        Label("Edit persona", systemImage: "pencil")
                    }
                }
            }
            if !persona.isBuiltIn {
                Button(role: .destructive) {
                    store.delete(persona)
                    appState.engine.resetSessions()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func isSelected(_ persona: Persona) -> Bool {
        if store.selectedId == nil {
            return persona.isBuiltIn && persona.instructions.isEmpty
        }
        return store.selectedId == persona.id
    }
}

// MARK: - What a persona does, in a line

/// The second line of a persona's row. A built-in one is described for
/// the person choosing it ("Improves your writing and keeps your
/// meaning"), not by the first words of what the model is told; one the
/// user wrote shows the first line of their own instructions.
enum PersonaSummary {

    static func line(for persona: Persona) -> String? {
        if persona.isBuiltIn, let known = builtInLine(persona.id.uuidString.uppercased()) {
            return known
        }
        let first = persona.instructions
            .split(whereSeparator: \.isNewline)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return first.isEmpty ? nil : first
    }

    /// By the built-ins' fixed ids (`Persona.builtIns`), read when the
    /// row is drawn, so the line follows the in-app language.
    private static func builtInLine(_ id: String) -> String? {
        switch id {
        case "00000000-0000-0000-0000-0000000000A1": return L10n.text("The AI as it is, without a role.")
        case "00000000-0000-0000-0000-0000000000A2": return L10n.text("Improves your writing and keeps your meaning.")
        case "00000000-0000-0000-0000-0000000000A3": return L10n.text("Explains things in plain words, with examples.")
        case "00000000-0000-0000-0000-0000000000A4": return L10n.text("Translates what you give it, and nothing else.")
        case "00000000-0000-0000-0000-0000000000A5": return L10n.text("Offers several ideas and builds on yours.")
        case "00000000-0000-0000-0000-0000000000A6": return L10n.text("Working code first, then a short explanation.")
        default: return nil
        }
    }
}

// MARK: - Editor

private struct PersonaEditor: View {
    @State var persona: Persona
    let onSave: (Persona) -> Void
    @Environment(\.dismiss) private var dismiss
    /// The width a tile asks of the grid: the tile, its ring and the gap
    /// to the next one, growing with the text as the tile does.
    @ScaledMetric(relativeTo: .body) private var tileColumn: CGFloat = DS.Size.featureTile + DS.Space.s

    /// Built-ins are shown, not edited; "Make a Copy" swaps in an editable
    /// custom copy, which Save then adds.
    private var isReadOnly: Bool { persona.isBuiltIn }

    private let symbols = ["star", "sparkles", "pencil.and.outline", "lightbulb",
                           "character.bubble", "chevron.left.forwardslash.chevron.right",
                           "book", "briefcase", "heart", "graduationcap", "fork.knife", "airplane"]

    /// What VoiceOver calls each icon, in the app language. SF Symbol names
    /// are English identifiers ("chevron left forwardslash chevron right").
    private static let symbolNames: [String: LocalizedStringKey] = [
        "star": "Star",
        "sparkles": "Sparkles",
        "pencil.and.outline": "Pencil",
        "lightbulb": "Light Bulb",
        "character.bubble": "Speech Bubble",
        "chevron.left.forwardslash.chevron.right": "Code",
        "book": "Book",
        "briefcase": "Briefcase",
        "heart": "Heart",
        "graduationcap": "Graduation Cap",
        "fork.knife": "Food",
        "airplane": "Airplane"
    ]

    private func symbolName(_ symbol: String) -> Text {
        if let key = Self.symbolNames[symbol] { return Text(key) }
        return Text(verbatim: symbol.replacingOccurrences(of: ".", with: " "))
    }

    var body: some View {
        NavigationStack {
            Form {
                if isReadOnly {
                    readOnlySections
                } else {
                    editableSections
                }
            }
            .navigationTitle("Persona")
            .dsFittedBarTitle("Persona")
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The same way out of both: the system's close button.
                // Reading a built-in confirms nothing, so there is no
                // checkmark there; the editable copy gets Save.
                DSCloseToolbarItem { dismiss() }
                if isReadOnly {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Make a Copy", systemImage: "plus.square.on.square") {
                            persona = Persona(
                                name: persona.name,
                                instructions: persona.instructions,
                                symbol: persona.symbol
                            )
                        }
                    }
                } else {
                    DSConfirmToolbarItem("Save", isEnabled: !persona.name.trimmingCharacters(in: .whitespaces).isEmpty) {
                        onSave(persona)
                        dismiss()
                    }
                }
            }
            // On a Mac a sheet does not inherit the window's control
            // styles (no effect on iOS).
            .macControlStyles()
        }
    }

    @ViewBuilder
    private var readOnlySections: some View {
        Section {
            DSSettingsRow(title: Text(verbatim: persona.name), systemImage: persona.symbol)
        } header: {
            Text("Name")
                .foregroundStyle(DS.Palette.textSecondary)
        }

        Section {
            Text(verbatim: persona.instructions)
                .dsText(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Instructions")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Built-in personas can't be changed. Make a copy to adjust one.")
                .dsText(.support)
        }
    }

    @ViewBuilder
    private var editableSections: some View {
        Section {
            TextField(L10n.text("Name"), text: $persona.name)
        } header: {
            Text("Name")
                .foregroundStyle(DS.Palette.textSecondary)
        }

        Section {
            TextField(
                L10n.text("Describe how the AI should behave..."),
                text: $persona.instructions,
                axis: .vertical
            )
            .lineLimit(4...10)
        } header: {
            Text("Instructions")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Written in the AI's own instructions. For example: answer only in bullet points, or always reply in formal Japanese.")
                .dsText(.support)
        }

        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: tileColumn))], spacing: DS.Space.m) {
                ForEach(symbols, id: \.self) { symbol in
                    let isChosen = persona.symbol == symbol
                    Button {
                        persona.symbol = symbol
                    } label: {
                        // Chosen is said twice: by the tile's colour and
                        // by a ring around it. Colour alone (pale blue
                        // among grey) was the only mark.
                        DSIconTile(symbol, tint: isChosen ? .accent : .neutral, size: DS.Size.featureTile)
                            .padding(DS.Space.xs)
                            .overlay {
                                if isChosen {
                                    DS.shape(DS.Radius.control + DS.Space.xs)
                                        .strokeBorder(DS.Palette.accent, lineWidth: DS.Space.xxs)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // A translated name, not the symbol's identifier, and
                    // VoiceOver learns which one is chosen.
                    .accessibilityLabel(symbolName(symbol))
                    .accessibilityAddTraits(persona.symbol == symbol ? [.isSelected] : [])
                }
            }
            .padding(.vertical, DS.Space.xs)
        } header: {
            Text("Icon")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}
