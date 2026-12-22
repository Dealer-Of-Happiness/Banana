//
//  MessageAttachmentsView.swift
//  AIGoodbye
//
//  The files of a sent message, above its text: pictures as one picture
//  or a grid, documents as chips with their names. Each opens on a tap.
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
        VStack(alignment: alignment, spacing: 6) {
            if pictures.count == 1, let picture = pictures.first {
                single(picture)
            } else if pictures.count > 1 {
                grid
                // The engine takes one picture a turn. The bubble says so,
                // so an answer about "the picture" is not a surprise.
                Text("The model looked at the first picture only.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
            }
            // Side by side while they fit, like the chips under an
            // answer: one to a line, two short file names took the
            // height of a paragraph.
            if !documents.isEmpty {
                ChipFlowLayout(spacing: 6, isTrailing: alignment == .trailing) {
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
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.blue.opacity(0.3), lineWidth: 1))
        }
    }

    private var grid: some View {
        let columns = Self.columnCount(for: pictures.count)
        return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(Array(stride(from: 0, to: pictures.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(Array(pictures[start..<min(start + columns, pictures.count)].enumerated()), id: \.element.id) { offset, picture in
                        pictureButton(picture, position: start + offset + 1) {
                            Image(uiImage: picture.image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: side, height: side)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.blue.opacity(0.3), lineWidth: 1))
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

    @ViewBuilder
    private func documentChip(_ document: MessageAttachment) -> some View {
        let chip = HStack(spacing: 6) {
            Image(systemName: documentSymbol(for: document.name))
                .accessibilityHidden(true)
            if document.name.isEmpty {
                Text("Document")
            } else {
                Text(verbatim: document.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)

        if document.hasFileId, let onOpenDocument {
            Button {
                onOpenDocument(document)
            } label: {
                chip
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(Capsule().fill(Color(.systemGray6)))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                    // The chip is small; the place to tap is not.
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Attached document: \(document.name)"))
            .accessibilityHint(Text("Double-tap to read it"))
        } else {
            // A document message saved before 4.0 names its file and
            // nothing more: there is nothing to open.
            chip
        }
    }
}
