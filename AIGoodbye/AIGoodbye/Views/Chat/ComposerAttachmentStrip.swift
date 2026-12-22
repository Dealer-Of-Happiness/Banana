//
//  ComposerAttachmentStrip.swift
//  AIGoodbye
//
//  What the composer shows above its text field, inside its panel: the
//  row of pictures and files waiting to be sent, the line that says a
//  message is being edited and the chip for "look this up online". And
//  the short notices that sit above the composer, and the overlay for
//  files dragged over the chat.
//

import SwiftUI
import UIKit

// MARK: - Attachment strip

/// Thumbnails and file cards for everything attached to the message
/// being written, each with its own remove button. One row that scrolls
/// sideways: six attachments at the largest text size would otherwise
/// take the screen from the conversation. It lives inside the composer's
/// panel (`ComposerPanel`'s accessory); until 4.0 it was a grey band
/// across the screen above it.
struct ComposerAttachmentStrip: View {
    let attachments: [ComposerAttachment]
    /// True while more files are still being read.
    let isImporting: Bool
    let onOpenImage: (UIImage) -> Void
    let onRemove: (UUID) -> Void

    /// Thumbnails grow with the text, up to a point: a picture is not
    /// easier to recognise at twice the size, and the remove button must
    /// stay beside it on screen.
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 56

    private var tileSide: CGFloat { min(side, 84) }
    /// The cross on a picture's corner: larger with the text, but never so
    /// large that it covers the picture it belongs to (at the largest
    /// size it was more than half of the thumbnail).
    @ScaledMetric(relativeTo: .title3) private var scaledCross: CGFloat = 22
    private var crossSide: CGFloat { min(scaledCross, 30) }
    private var pictureCount: Int { attachments.filter(\.isImage).count }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DS.Space.s) {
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
                .padding(.horizontal, DS.Space.s)
                // Room for the cross that sits on a picture's corner.
                .padding(.top, DS.Space.s)
            }
            // The model reads one picture a turn. Said before sending,
            // not discovered from an answer that ignores the others.
            if pictureCount > 1 {
                Text("The model looks at the first picture. The others are kept with the message.")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DS.Space.m)
                    // A note under the strip, not the conversation: at
                    // the largest sizes it took four lines from it.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .clipShape(DS.shape(DS.Radius.control))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Attached image \(position)"))
            .accessibilityHint(Text("Double-tap to view full screen"))
            .overlay(alignment: .topTrailing) {
                cornerRemoveButton(for: attachment, label: Text("Remove attached image \(position)"))
            }
        case .document(let name, _):
            HStack(spacing: DS.Space.s) {
                DSIconTile(documentSymbol(for: name))
                Text(verbatim: name)
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
                    .accessibilityLabel(Text("Attached document: \(name)"))
                Button {
                    // Not animated: the panel's height is the room the
                    // transcript is given, and the transcript does not
                    // animate.
                    onRemove(attachment.id)
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.dsIcon)
                .accessibilityLabel(Text("Remove \(name)"))
            }
            .padding(.leading, DS.Space.s)
            .frame(minWidth: 140, maxWidth: 240, minHeight: tileSide, alignment: .leading)
            .background(DS.Palette.surface, in: DS.shape(DS.Radius.control))
        }
    }

    /// A small cross on a picture's corner with a full-size place to tap:
    /// the tile's top padding in the row is its own.
    private func cornerRemoveButton(for attachment: ComposerAttachment, label: Text) -> some View {
        Button {
            // Not animated, as for a document's.
            onRemove(attachment.id)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: crossSide))
                .symbolRenderingMode(.palette)
                .foregroundStyle(DS.Palette.onFill, DS.Palette.textSecondary)
                .frame(width: DS.Size.touchTarget, height: DS.Size.touchTarget, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: DS.Space.s, y: -DS.Space.s)
        .accessibilityLabel(label)
    }
}

// MARK: - Editing line

/// At the top of the composer's panel while one of the user's messages
/// is open in it. Says what Send will do, and how to get out.
struct EditingMessageBar: View {
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "pencil")
                .fontWeight(DS.Symbol.tile)
                .foregroundStyle(DS.Palette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text("Editing your message")
                    .font(DS.TextRole.detail.font.weight(.medium))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Sending starts a new version. The earlier one is kept.")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(action: onCancel) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.dsIcon)
            .accessibilityLabel(Text("Cancel editing"))
        }
        .padding(.leading, DS.Space.m)
        .padding(.top, DS.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The line says how the composer works just now; it does not
        // get to take the screen at the largest text sizes.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editing-bar")
    }
}

// MARK: - "Look up online"

/// In the composer's panel while the next message is to be looked up
/// online: says so in words, with a way to change one's mind. The switch
/// itself is in the tools menu. Until 4.0 it was a globe between the
/// plus and the field, a third round button with no word on it.
struct LookupChip: View {
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            DSChip("Look Up Online", systemImage: "globe", tint: .accent)
                .accessibilityHint(Text("Looks this message up on Wikipedia"))
            Button(action: onRemove) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.dsIcon)
            .accessibilityLabel(Text("Don't look this message up online"))
        }
        .padding(.leading, DS.Space.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup-chip")
    }
}

// MARK: - Notice

/// A short message above the composer with a way to dismiss it: the
/// attachment limit, a document an answer had to do without.
struct ComposerNotice: View {
    enum Tone {
        case information, warning
    }

    let text: String
    var tone: Tone = .information
    let onDismiss: () -> Void

    var body: some View {
        DSBanner(tone == .warning ? .warning : .info, message: Text(verbatim: text), onDismiss: onDismiss)
            .chatDockSurface()
    }
}

// MARK: - "Set up your AI model"

/// Above the composer while no model can answer yet: one line that says
/// so and opens Setup, the whole of it a button. In the info banner's
/// colours (`DSBanner`), on one line: with the button under the sentence
/// it was as tall as the composer itself, on every screen of a new user.
struct SetupPrompt: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.m) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.body.weight(DS.Symbol.tile))
                    .foregroundStyle(DS.Palette.accent)
                    .accessibilityHidden(true)
                Text("Set up your AI model to start chatting")
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(DS.Symbol.accessory))
                    .foregroundStyle(DS.Palette.accent)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
            .background(DS.Palette.accentSoft, in: DS.shape(DS.Radius.control))
            .chatDockSurface()
            .contentShape(DS.shape(DS.Radius.control))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("setup-prompt")
    }
}

extension View {
    /// An opaque background for a sheet of the chat that is read: an
    /// answer's details, the memories it used, a note. At its medium
    /// height a sheet is glass by default, and the chat behind these
    /// showed through as coloured blurs under the rows: the user's
    /// bubble as a violet smear behind "Written by".
    func chatSheetBackground(_ color: Color = DS.Palette.backgroundGrouped) -> some View {
        presentationBackground(color)
    }

    /// The page's colour behind something that sits above the composer
    /// (a banner, a status card). Their own colours are tints, and the
    /// transcript scrolls under them: without this the last lines of an
    /// answer showed through a notice.
    func chatDockSurface() -> some View {
        background(DS.Palette.background, in: DS.shape(DS.Radius.control))
    }
}

// MARK: - Drop target

/// Shown over the chat while files are dragged across it on an iPad.
struct DropTargetOverlay: View {
    var body: some View {
        DS.shape(DS.Radius.card)
            .strokeBorder(DS.Palette.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            .background(DS.Palette.accentSoft, in: DS.shape(DS.Radius.card))
            .overlay {
                Label("Drop to attach", systemImage: "paperclip")
                    .dsText(.sectionTitle)
                    .padding(.horizontal, DS.Space.l)
                    .frame(minHeight: DS.Size.touchTarget)
                    .dsGlass()
            }
            .padding(DS.Space.m)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
