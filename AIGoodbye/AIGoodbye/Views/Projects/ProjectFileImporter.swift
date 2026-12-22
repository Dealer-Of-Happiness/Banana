//
//  ProjectFileImporter.swift
//  AIGoodbye
//
//  Reads a file or a scan and adds its text to a project. The reading is
//  the chat's and the Knowledge Library's own (a PDF's text layer, then
//  on-device OCR for a scan; `DocumentText` for everything else), so a file
//  that works in a chat works here and the other way round.
//

import SwiftUI
import UIKit
import VisionKit

@MainActor
enum ProjectFileImporter {

    /// What an import has to tell the user, if anything.
    struct Report: Equatable {
        /// Nothing was added, and why.
        var error: String?
        /// The file was added, with something left out.
        var notice: String?

        static let done = Report()
        static func failed(_ message: String) -> Report { Report(error: message) }
    }

    /// Add the file at `url` to the project.
    ///
    /// - Parameters:
    ///   - securityScoped: true for a file from the system picker, which
    ///     has to be opened for access first; false for a file already
    ///     inside the app's own container.
    ///   - readPDF: the chat's PDF reader
    ///     (`ChatViewModel.extractTextFromPDF`), handed in so that this
    ///     does not need a chat to exist.
    static func importFile(
        at url: URL,
        into folderId: UUID,
        securityScoped: Bool = true,
        projects: ProjectStore? = nil,
        readPDF: (URL) async throws -> String
    ) async -> Report {
        let projects = projects ?? .shared
        let name = url.lastPathComponent

        if securityScoped {
            guard url.startAccessingSecurityScopedResource() else {
                return .failed(L10n.text("This file can't be accessed. Try picking it again."))
            }
        }
        defer {
            if securityScoped { url.stopAccessingSecurityScopedResource() }
        }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > ProjectFiles.maxImportBytes {
            let limit = AIModel.formattedBytes(Int64(ProjectFiles.maxImportBytes))
            return .failed(L10n.text("This file is too large to import. The limit is \(limit)."))
        }

        do {
            let text: String
            if url.pathExtension.lowercased() == "pdf" {
                text = try await readPDF(url)
            } else {
                text = try await Task.detached(priority: .userInitiated) {
                    try DocumentText.read(url)
                }.value
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .failed(L10n.text("No readable text was found in \(name)."))
            }
            try await projects.addDocument(name: name, fullText: trimmed, to: folderId)
            return .done
        } catch let error as ProjectError {
            return .failed(error.localizedDescription)
        } catch {
            return .failed(L10n.text("Couldn't read \(name): \(error.localizedDescription)"))
        }
    }

    /// Read a scan with on-device OCR and add its text to the project.
    ///
    /// One page at a time, each released before the next, and nothing
    /// written to disk on the way, as in `ChatViewModel.processScan`: these
    /// are people's contracts and letters.
    ///
    /// - Parameter progress: called with 0...1 as pages are read.
    static func importScan(
        _ scan: VNDocumentCameraScan,
        into folderId: UUID,
        appLanguage: AppLanguage,
        projects: ProjectStore? = nil,
        progress: (Double) -> Void
    ) async -> Report {
        let projects = projects ?? .shared
        let total = scan.pageCount
        guard total > 0 else { return .done }

        let languages = TextRecognizer.languages(for: appLanguage)
        let readable = min(total, DocumentScannerView.maximumPages)
        var pages: [String] = []
        var failed = 0

        for index in 0..<readable {
            if Task.isCancelled { break }
            let image: UIImage? = autoreleasepool { scan.imageOfPage(at: index) }
            progress(Double(index) / Double(readable))
            guard let image else {
                failed += 1
                continue
            }
            let page = await TextRecognizer.text(in: image, languages: languages)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Numbered by its place in the scan, so a page without text
            // does not renumber the ones after it.
            if page.isEmpty {
                failed += 1
            } else {
                pages.append(readable > 1 ? "\(L10n.text("Page \(index + 1)"))\n\n\(page)" : page)
            }
            progress(Double(index + 1) / Double(readable))
            await Task.yield()
        }

        let text = pages.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failed(L10n.text("No readable text was found in this scan. Try again with more light, or hold the camera steady."))
        }

        let name = L10n.text("Scan \(Date().aigFormatted(date: .abbreviated, time: .shortened))")
        do {
            try await projects.addDocument(name: name, fullText: text, to: folderId)
        } catch let error as ProjectError {
            return .failed(error.localizedDescription)
        } catch {
            return .failed(L10n.text("Couldn't save the scan: \(error.localizedDescription)"))
        }

        if total > readable {
            return Report(notice: L10n.text("Only the first \(readable) pages were read. Scan the rest separately."))
        } else if failed == 1 {
            return Report(notice: L10n.text("One page had no readable text and was left out."))
        } else if failed > 0 {
            return Report(notice: L10n.text("\(failed) of \(readable) pages had no readable text and were left out."))
        }
        return .done
    }
}

#if DEBUG
/// A text file for UI tests, made on the device: the system file picker
/// cannot be driven from a test, so with `AIG_TEST_PROJECT_FILE=1` "Add
/// File" imports this one through the same path a picked file takes.
/// Invented contents.
enum ProjectTestFile {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_TEST_PROJECT_FILE"] == "1"
    }

    static func make() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Kitchen measurements.txt")
        let text = """
        Kitchen measurements

        The kitchen is 3.2 by 4.1 meters. The window faces north and is 1.4 meters wide.
        The countertop will be oak, 62 centimeters deep.
        The carpenter is Jonas von Halden from Lindau. He starts in the second week of March.
        """
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
#endif
