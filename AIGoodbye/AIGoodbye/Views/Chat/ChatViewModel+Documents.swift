//
//  ChatViewModel+Documents.swift
//  AIGoodbye
//
//  Documents and scans: read, stored for retrieval and attached to
//  the next message.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers
import PDFKit
import VisionKit

extension ChatViewModel {

    // MARK: - Document Handling

    /// Largest file the importer will open. Only ~4,000 characters are used,
    /// so anything bigger than this is pointless to read into memory.
    private static let maxImportBytes: Int64 = 25 * 1024 * 1024

    func processDocuments(_ urls: [URL]) async {
        guard let url = urls.first else { return }

        // Replacing an unsent attachment: don't strand the old text on disk.
        clearPendingDocument()

        do {
            guard url.startAccessingSecurityScopedResource() else {
                throw DocumentError.accessDenied
            }
            defer { url.stopAccessingSecurityScopedResource() }

            // Size cap: without it a huge file is read fully into memory.
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               Int64(size) > Self.maxImportBytes {
                let limit = ByteCountFormatter.string(fromByteCount: Self.maxImportBytes, countStyle: .file)
                presentImportError(L10n.text("This file is too large to import. The limit is \(limit)."))
                return
            }

            let content: String
            switch url.pathExtension.lowercased() {
            case "pdf":
                content = try await extractTextFromPDF(url)
            default:
                // Read and decode off the main thread.
                content = try await Task.detached(priority: .userInitiated) {
                    try DocumentText.read(url)
                }.value
            }

            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                presentImportError(L10n.text("No readable text was found in \(url.lastPathComponent)."))
                return
            }

            // Store the WHOLE document for retrieval; keep a short preview
            // for summaries. The AI can then answer questions about any part
            // of the document, not just the first page.
            pendingDocumentName = url.lastPathComponent
            pendingDocumentContent = String(trimmed.prefix(4000))
            pendingDocumentId = try await DocumentIndex.shared.store(
                name: url.lastPathComponent, fullText: trimmed
            )
        } catch {
            presentImportError(L10n.text("Couldn't read \(url.lastPathComponent): \(error.localizedDescription)"))
        }
    }

    /// Handle a file handed over by the share extension (already inside our
    /// own container, so no security-scoped access is needed).
    func processSharedFile(_ url: URL, displayName: String) async {
        clearPendingDocument()

        // The share sheet offers the app for any file. The same cap as the
        // picker: this used to read a shared video whole, on the main actor.
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           Int64(size) > Self.maxImportBytes {
            let limit = ByteCountFormatter.string(fromByteCount: Self.maxImportBytes, countStyle: .file)
            presentImportError(L10n.text("This file is too large to import. The limit is \(limit)."))
            return
        }

        // Images become an attachment; everything else is read as a document.
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .image) {
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
                return ImageNormalizer.attachment(image)
            }.value
            if let image {
                pendingImage = image
                pendingImageId = UUID()
            } else {
                presentImportError(L10n.text("This photo couldn't be read. Try a different one."))
            }
            return
        }

        do {
            let text: String
            if url.pathExtension.lowercased() == "pdf" {
                text = try await extractTextFromPDF(url)
            } else {
                text = try await Task.detached(priority: .userInitiated) {
                    try DocumentText.read(url)
                }.value
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                presentImportError(L10n.text("No readable text was found in \(displayName)."))
                return
            }
            pendingDocumentName = displayName
            pendingDocumentContent = String(trimmed.prefix(4000))
            pendingDocumentId = try await DocumentIndex.shared.store(name: displayName, fullText: trimmed)
        } catch {
            presentImportError(L10n.text("Couldn't read \(displayName): \(error.localizedDescription)"))
        }
    }

    func clearPendingDocument() {
        if let id = pendingDocumentId {
            // Never sent: remove the stored text again.
            Task { await DocumentIndex.shared.removeDocument(id) }
        }
        pendingDocumentName = nil
        pendingDocumentContent = nil
        pendingDocumentId = nil
    }

    /// Text of a PDF: its text layer, or on-device OCR when it has none
    /// (a scan). Shared with the Knowledge Library importer.
    func extractTextFromPDF(_ url: URL) async throws -> String {
        // PDF parsing happens off the main thread.
        let embedded = try await Task.detached(priority: .userInitiated) {
            guard let document = PDFDocument(url: url) else {
                throw DocumentError.invalidDocument
            }

            var fullText = ""
            let pageCount = min(document.pageCount, 300)
            for pageIndex in 0..<pageCount {
                // Dates of a table back beside their entries (see `PDFText`).
                if let page = document.page(at: pageIndex),
                   let pageText = PDFText.text(of: page, layout: pageIndex < PDFText.maximumLaidOutPages) {
                    fullText += "[Page \(pageIndex + 1)]\n\(pageText)\n\n"
                }
            }
            return fullText
        }.value

        // A scanned PDF is images with no text layer: PDFKit returns nothing
        // useful, so read the pages with on-device OCR instead.
        let meaningful = embedded
            .replacingOccurrences(of: "[Page ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if meaningful.count >= 40 { return embedded }

        isRecognizingText = true
        defer { isRecognizingText = false }
        let languages = TextRecognizer.languages(for: appState?.settings.appLanguage ?? .automatic)
        let recognized = await TextRecognizer.text(inScannedPDF: url, languages: languages)
        return recognized.isEmpty ? embedded : recognized
    }

    // MARK: - Scanning

    /// Read a scan with on-device OCR and attach the text as a document, so
    /// the AI can answer questions about a piece of paper.
    ///
    /// One page is decoded at a time and released before the next, and the
    /// loop yields between pages so the screen keeps drawing its progress.
    /// Nothing is written to disk on the way: these are people's contracts
    /// and medical letters.
    func processScan(_ scan: VNDocumentCameraScan) async {
        let totalScanned = scan.pageCount
        guard totalScanned > 0 else { return }
        clearPendingDocument()

        isRecognizingText = true
        scanProgress = 0
        defer {
            isRecognizingText = false
            scanProgress = 0
        }

        let languages = TextRecognizer.languages(for: appState?.settings.appLanguage ?? .automatic)
        let readable = min(totalScanned, DocumentScannerView.maximumPages)
        var pages: [String] = []
        var failed = 0

        for index in 0..<readable {
            if Task.isCancelled { break }
            let image: UIImage? = autoreleasepool { scan.imageOfPage(at: index) }
            scanProgress = Double(index) / Double(readable)
            guard let image else {
                failed += 1
                continue
            }
            let page = await TextRecognizer.text(in: image, languages: languages)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Numbered by its true position in the scan. Numbering by
            // position in the surviving array meant that losing page 1 quietly
            // relabelled page 2 as "Page 1", and the document then
            // misrepresented itself.
            if page.isEmpty {
                failed += 1
            } else {
                pages.append(readable > 1 ? "\(L10n.text("Page \(index + 1)"))\n\n\(page)" : page)
            }
            scanProgress = Double(index + 1) / Double(readable)
            await Task.yield()
        }

        let trimmed = pages.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            presentImportError(L10n.text("No readable text was found in this scan. Try again with more light, or hold the camera steady."))
            return
        }

        // In the app's language, not the device's.
        let name = L10n.text("Scan \(Date().aigFormatted(date: .abbreviated, time: .shortened))")
        pendingDocumentName = name
        pendingDocumentContent = String(trimmed.prefix(4000))
        do {
            pendingDocumentId = try await DocumentIndex.shared.store(name: name, fullText: trimmed)
        } catch {
            pendingDocumentName = nil
            pendingDocumentContent = nil
            presentImportError(L10n.text("Couldn't save the scan: \(error.localizedDescription)"))
            return
        }

        // Say what was left out rather than quietly handing over a document
        // with pages missing from it.
        if totalScanned > readable {
            scanNotice = L10n.text("Only the first \(readable) pages were read. Scan the rest separately.")
        } else if failed == 1 {
            scanNotice = L10n.text("One page had no readable text and was left out.")
        } else if failed > 0 {
            scanNotice = L10n.text("\(failed) of \(readable) pages had no readable text and were left out.")
        }
    }

    enum DocumentError: LocalizedError {
        case accessDenied
        case invalidDocument

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                return L10n.text("This file can't be accessed. Try picking it again.")
            case .invalidDocument:
                return L10n.text("This document couldn't be opened.")
            }
        }
    }
}
