//
//  MessageAttachmentsView.swift
//  AIGoodbye
//
//  The files of a sent message, above its text: pictures as one picture
//  or a grid, documents as cards with their names. Each opens on a tap.
//

import SwiftUI
import UIKit

/// One picture of a message, loaded for the bubble.
struct AttachedPicture: Identifiable {
    let id: UUID
    let image: UIImage
}

struct MessageAttachmentsView: View {
    let pictures: [AttachedPicture]
    let documents: [MessageAttachment]
    /// Trailing for the user's bubbles, leading otherwise.
    let alignment: HorizontalAlignment
    /// Opens a picture full screen; nil when it cannot be opened.
    var onOpenPicture: ((UUID) -> Void)?
    /// Opens a document's text; called only for one that has a file.
    var onOpenDocument: ((MessageAttachment) -> Void)?

    /// Thumbnails follow the text size a little: a grid of pictures is
    /// looked at, not read, and three across must still fit a phone at
    /// the largest sizes.
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 84

    private var side: CGFloat { min(scaledSide, 104) }
    @DSRoom private var room

    /// Two across for two or four pictures, three across from five on:
    /// the grid never ends in a row with one orphan beside two gaps.
    nonisolated static func columnCount(for pictureCount: Int) -> Int {
        switch pictureCount {
        case ...1: return 1
        case 2, 4: return 2
        default: return 3
        }
    }

    var body: some View {
        VStack(alignment: alignment, spacing: DS.Space.s) {
            if pictures.count == 1, let picture = pictures.first {
                single(picture)
            } else if pictures.count > 1 {
                grid
                // The engine takes one picture a turn. The bubble says so,
                // so an answer about "the picture" is not a surprise.
                Text("The model looked at the first picture only.")
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
            }
            // Side by side while they fit, like the chips under an
            // answer: one to a line, two short file names took the
            // height of a paragraph.
            if !documents.isEmpty {
                ChipFlowLayout(spacing: DS.Space.s, isTrailing: alignment == .trailing) {
                    ForEach(documents) { document in
                        documentChip(document)
                    }
                }
            }
        }
    }

    // MARK: Pictures

    private func single(_ picture: AttachedPicture) -> some View {
        pictureButton(picture, position: nil) {
            Image(uiImage: picture.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 250, maxHeight: 200)
                .clipShape(DS.shape(DS.Radius.control))
        }
    }

    private var grid: some View {
        let columns = Self.columnCount(for: pictures.count)
        return Grid(horizontalSpacing: DS.Space.xs, verticalSpacing: DS.Space.xs) {
            ForEach(Array(stride(from: 0, to: pictures.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(Array(pictures[start..<min(start + columns, pictures.count)].enumerated()), id: \.element.id) { offset, picture in
                        pictureButton(picture, position: start + offset + 1) {
                            // A square of `side`, or smaller where three
                            // of them are wider than the chat: at a fixed
                            // 104 pt, three were 320 pt across, and on a
                            // narrow screen with large text the whole
                            // transcript, composer included, was pushed
                            // out of both edges of the screen.
                            Color.clear
                                .frame(idealWidth: side, maxWidth: side, idealHeight: side, maxHeight: side)
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    Image(uiImage: picture.image)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .clipShape(DS.shape(DS.Radius.small))
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pictureButton<Label: View>(
        _ picture: AttachedPicture, position: Int?, @ViewBuilder label: () -> Label
    ) -> some View {
        let name = position.map { Text("Attached image \($0)") } ?? Text("Attached image")
        if let onOpenPicture {
            // A photo of a form or a label has to be readable again
            // later; a thumbnail is not that.
            Button {
                onOpenPicture(picture.id)
            } label: {
                label()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityHint(Text("Double-tap to view full screen"))
        } else {
            label().accessibilityLabel(name)
        }
    }

    // MARK: Documents

    /// A card with the file's name. Until 4.0 the file a question was
    /// about was an 11 pt symbol and a grey caption above the bubble.
    @ViewBuilder
    private func documentChip(_ document: MessageAttachment) -> some View {
        let card = HStack(spacing: DS.Space.s) {
            DSIconTile(documentSymbol(for: document.name))
            Group {
                if document.name.isEmpty {
                    Text("Document")
                } else {
                    Text(verbatim: document.name)
                        .lineLimit(room.isTight ? 3 : 1)
                        .truncationMode(.middle)
                }
            }
            .font(DS.TextRole.detail.font)
            .foregroundStyle(DS.Palette.textPrimary)
        }
        .padding(.leading, DS.Space.s)
        .padding(.trailing, DS.Space.m)
        .frame(minHeight: DS.Size.touchTarget)
        .background(DS.Palette.surface, in: DS.shape(DS.Radius.control))

        if document.hasFileId, let onOpenDocument {
            Button {
                onOpenDocument(document)
            } label: {
                card.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Attached document: \(document.name)"))
            .accessibilityHint(Text("Double-tap to read it"))
        } else {
            // A document message saved before 4.0 names its file and
            // nothing more: there is nothing to open.
            card
        }
    }
}
