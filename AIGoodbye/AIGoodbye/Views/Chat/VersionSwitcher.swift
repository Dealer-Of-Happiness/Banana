//
//  VersionSwitcher.swift
//  AIGoodbye
//
//  The compact "2 of 3" control with its two arrows: under a message of
//  the user's that was edited (the versions of the chat from there on),
//  and under an answer that was regenerated (the versions of the answer).
//

import SwiftUI

struct VersionSwitcher: View {
    /// What the versions are of: decides the wording, nothing else.
    enum Subject {
        /// An edited message of the user's, with the answers after it.
        case message
        /// A regenerated answer.
        case answer
    }

    let position: VersionPosition
    let subject: Subject
    /// False while an answer is being written: the tail is about to change.
    var isEnabled = true
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onDelete: () -> Void

    @State private var confirmingDelete = false

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", label: Text("Previous version"), isOn: position.hasPrevious, action: onPrevious)
                .accessibilityIdentifier(subject == .message ? "message-version-previous" : "answer-version-previous")

            Text(verbatim: position.label)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel(Text("Version \(position.index + 1) of \(position.count)"))
                .accessibilityIdentifier(subject == .message ? "message-version" : "answer-version")

            arrow("chevron.right", label: Text("Next version"), isOn: position.hasNext, action: onNext)
                .accessibilityIdentifier(subject == .message ? "message-version-next" : "answer-version-next")

            Menu {
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Delete this version", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!isEnabled)
            .accessibilityLabel(Text("Version options"))
            .accessibilityIdentifier(subject == .message ? "message-version-options" : "answer-version-options")
        }
        .accessibilityElement(children: .contain)
        .confirmationDialog(
            subject == .message ? Text("Delete this version of your message?") : Text("Delete this version of the answer?"),
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete this version", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            subject == .message
                ? Text("This version of your message and the answers after it will be deleted. The other versions stay. This can't be undone.")
                : Text("The other versions of this answer stay. This can't be undone.")
        }
    }

    private func arrow(_ symbol: String, label: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn && isEnabled ? Color.tintedBlue : Color.secondary.opacity(0.5))
        .disabled(!isOn || !isEnabled)
        .accessibilityLabel(label)
    }
}

// MARK: - "Try again with another model"

/// The submenu of an answer's menu that asks the question again with
/// another model. A view of its own, so that the list of models (each one
/// is looked for on disk) is worked out when the menu is shown and not
/// every time the transcript is redrawn.
struct OtherModelsMenu: View {
    @ObservedObject var viewModel: ChatViewModel
    let answer: Message

    var body: some View {
        let models = viewModel.otherModels
        if !models.isEmpty {
            Menu {
                ForEach(models) { model in
                    Button {
                        viewModel.regenerate(answer, with: model)
                    } label: {
                        Text(verbatim: model.name)
                    }
                }
            } label: {
                Label("Try Again with Another Model", systemImage: "cpu")
            }
        }
    }
}
