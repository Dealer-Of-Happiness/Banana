//
//  SelectableTextSheet.swift
//  AIGoodbye
//
//  The Select Text sheet of a message.
//

import SwiftUI
import UIKit

// MARK: - Select Text

/// Text handed to the Select Text sheet or the share sheet.
struct SelectableText: Identifiable {
    let id = UUID()
    let text: String
}

/// A message in a real text view, with selection handles, so one sentence,
/// one bullet or one number can be copied out of a long answer.
struct SelectableTextSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SelectableTextView(text: text)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(Text("Select Text"))
                .dsFittedBarTitle(Text("Select Text"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { DSCloseToolbarItem { dismiss() } }
        }
        .macControlStyles()
    }
}

private struct SelectableTextView: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.backgroundColor = .systemBackground
        view.textContainerInset = UIEdgeInsets(top: DS.Space.l, left: DS.Space.l, bottom: DS.Space.l, right: DS.Space.l)
        view.alwaysBounceVertical = true
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
    }
}
