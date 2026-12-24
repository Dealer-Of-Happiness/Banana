//
//  VocabularyView.swift
//  AIGoodbye
//
//  Words the recognizer should get right: colleagues' names, product names,
//  medical or legal terms.
//
//  Speech models are measurably weakest on exactly these words, and they are
//  also the ones a reader notices immediately when a transcript gets them
//  wrong. This list is handed to the recognizer before every recording.
//

import SwiftUI

struct VocabularyView: View {
    /// The switches that decide what this screen may say about where
    /// data is kept (`ScreenTruth`).
    @ScreenTruth.Watching private var truth
    @ObservedObject private var store = RecordingStore.shared
    @State private var newWord = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        List {
            Section {
                HStack(spacing: DS.Space.s) {
                    TextField("Add a name or word", text: $newWord)
                        .focused($isFocused)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button(action: add) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.dsIcon(.filled))
                    .disabled(trimmed.isEmpty)
                    .accessibilityLabel(Text("Add word"))
                }
            } footer: {
                Text(verbatim: ScreenTruth.vocabulary(truth))
            }

            if store.customVocabulary.isEmpty {
                Section {
                    DSEmptyState(
                        systemImage: "character.book.closed",
                        title: "No Names or Words Yet",
                        message: "Add the names of people, places and products you talk about."
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(store.customVocabulary, id: \.self) { word in
                        Text(word)
                            .dsText(.body)
                    }
                    .onDelete { offsets in
                        // Map first: the offsets index the live array.
                        let doomed = offsets.map { store.customVocabulary[$0] }
                        store.customVocabulary.removeAll { doomed.contains($0) }
                    }
                } header: {
                    Text("Words")
                }
            }
        }
        // The same name as the row that leads here: it used to change on
        // the way in ("Names and words to get right", then "Get These Right").
        .navigationTitle(Text("Names and Words"))
        .dsFittedBarTitle(Text("Names and Words"))
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }

    private var trimmed: String {
        newWord.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func add() {
        let word = trimmed
        guard !word.isEmpty,
              !store.customVocabulary.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame })
        else { return }
        store.customVocabulary.append(word)
        newWord = ""
        isFocused = true
    }
}
