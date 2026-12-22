//
//  ProjectChatChip.swift
//  AIGoodbye
//
//  The chip at the top of a chat that belongs to a project: it names the
//  project, so that nobody wonders why this chat answers in formal German,
//  and opens the project's screen.
//
//  Self-contained, for the chat to embed in one line:
//
//      ProjectChatChip(folderId: appState.currentConversation?.folderId)
//
//  It draws nothing for a chat outside a project. It is a row in the chat's
//  own layout rather than a custom view in the navigation bar, because the
//  bar of an iPhone Duo held closed shows only items with a symbol and
//  drops custom views (see `ChatView.toolbarContent`).
//

import SwiftUI

struct ProjectChatChip: View {
    /// The chat's folder, or nil when it is in none.
    let folderId: UUID?

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var projects = ProjectStore.shared
    @State private var shown: ProjectRef?

    private var project: ProjectRef? {
        guard let folderId,
              let folder = appState.conversationManager.folders.first(where: { $0.id == folderId }) else { return nil }
        return ProjectRef(folder)
    }

    var body: some View {
        if let project {
            Button {
                shown = project
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(.yellow)
                    Text(project.name)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
                // The capsule is small; the touch target is not.
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Project: \(project.name)"))
            .accessibilityHint(Text(hint(for: project)))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("project-chat-chip")
            .sheet(item: $shown) { project in
                ProjectView(project: project)
                    .environmentObject(appState)
            }
        }
    }

    /// What VoiceOver adds: whether this chat is following instructions,
    /// which is what the chip is there to make visible.
    private func hint(for project: ProjectRef) -> String {
        projects.settings(for: project.id).instructions.isEmpty
            ? L10n.text("Opens the project")
            : L10n.text("This chat follows the project's instructions. Opens the project.")
    }
}
