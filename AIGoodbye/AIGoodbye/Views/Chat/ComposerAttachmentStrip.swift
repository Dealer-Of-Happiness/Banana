//
//  ComposerAttachmentStrip.swift
//  AIGoodbye
//
//  What sits between the transcript and the text field: the row of
//  pictures and files waiting to be sent, the bar that says a message is
//  being edited, and the short notices that belong to the composer.
//

import SwiftUI
import UIKit

// MARK: - Attachment strip

/// Thumbnails and file chips for everything attached to the message
/// being written, each with its own remove button. One row that scrolls
/// sideways: six attachments at the largest text size would otherwise
/// take the screen from the conversation.
struct ComposerAttachmentStrip: View {
    let attachments: [ComposerAttachment]
    /// True while more files are still being read.
    let isImporting: Bool
    let onOpenImage: (UIImage) -> Void
    let onRemove: (UUID) -> Void

    /// Thumbnails grow with the text, up to a point: a picture is not
    /// easier to recognise at twice the size, and the remove button must
    /// stay beside it on screen.
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 64

    private var tileSide: CGFloat { min(side, 96) }
    /// The cross on a tile's corner: larger with the text, but never so
    /// large that it covers the picture it belongs to (at the largest
    /// size it was more than half of the thumbnail).
    @ScaledMetric(relativeTo: .title3) private var scaledCross: CGFloat = 22
    private var crossSide: CGFloat { min(scaledCross, 30) }
    private var pictureCount: Int { attachments.filter(\.isImage).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    // Pictures come first and are numbered among
                    // themselves: "image 2" is the second picture, however
                    // many files there are.
                    ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                        tile(attachment, position: index + 1)
                    }
                    if isImporting {
                        ProgressView()
                            .frame(width: tileSide, height: tileSide)
                            .accessibilityLabel(Text("Adding attachments"))
                    }
                }
                .padding(.horizontal)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }
            // The model reads one picture a turn. Said before sending,
            // not discovered from an answer that ignores the others.
            if pictureCount > 1 {
                Text("The model looks at the first picture. The others are kept with the message.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                    // A note under the strip, not the conversation: at
                    // the largest sizes it took four lines from it.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray6))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Attachments"))
        .accessibilityIdentifier("composer-attachments")
    }

    @ViewBuilder
    private func tile(_ attachment: ComposerAttachment, position: Int) -> some View {
        switch attachment.content {
        case .image(let image):
            Button {
                onOpenImage(image)
            } label: {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: tileSide, height: tileSide)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Attached image \(position)"))
            .accessibilityHint(Text("Double-tap to view full screen"))
            .overlay(alignment: .topTrailing) {
                removeButton(for: attachment, label: Text("Remove attached image \(position)"))
            }
        case .document(let name, _):
            HStack(spacing: 8) {
                Image(systemName: documentSymbol(for: name))
                    .font(.title3)
                    .foregroundStyle(.blue)
                    .accessibilityHidden(true)
                Text(verbatim: name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            .padding(.leading, 10)
            // Room for the remove button, which sits on the corner.
            .padding(.trailing, 26)
            .frame(minWidth: 120, maxWidth: 220, minHeight: tileSide, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.systemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Attached document: \(name)"))
            .overlay(alignment: .topTrailing) {
                removeButton(for: attachment, label: Text("Remove \(name)"))
            }
        }
    }

    /// A small cross on the tile's corner with a full-size place to tap:
    /// the tile's top and trailing padding in the row is its own.
    private func removeButton(for attachment: ComposerAttachment, label: Text) -> some View {
        Button {
            // Not animated: the strip's height is the transcript's too,
            // and the transcript does not animate.
            onRemove(attachment.id)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: crossSide))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color(.systemGray))
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: 8, y: -8)
        .accessibilityLabel(label)
    }
}

// MARK: - Editing bar

/// Above the composer while one of the user's messages is open in it.
/// Says what Send will do, and how to get out.
struct EditingMessageBar: View {
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil")
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Editing your message")
                    .font(.subheadline.weight(.medium))
                Text("Sending starts a new version. The earlier one is kept.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("Cancel editing"))
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editing-bar")
    }
}

// MARK: - Notice

/// A short line above the composer with a way to dismiss it: the
/// attachment limit, a document an answer had to do without.
struct ComposerNotice: View {
    enum Tone {
        case information, warning
    }

    let text: String
    var tone: Tone = .information
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: tone == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(tone == .warning ? Color.orange : Color.blue)
                .padding(.top, 12)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("Dismiss"))
        }
        .padding(.leading, 10)
        .background((tone == .warning ? Color.orange : Color.blue).opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.bottom, 4)
        // Grows with the text up to a point: at the largest sizes one
        // notice filled the screen and pushed the chat off it. VoiceOver
        // reads all of it either way.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Drop target

/// Shown over the chat while files are dragged across it on an iPad.
struct DropTargetOverlay: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Color.blue, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.blue.opacity(0.12)))
            .overlay {
                Label("Drop to attach", systemImage: "paperclip")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(.regularMaterial))
            }
            .padding(12)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
