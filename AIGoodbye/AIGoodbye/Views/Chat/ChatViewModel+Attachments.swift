//
//  ChatViewModel+Attachments.swift
//  AIGoodbye
//
//  Photos: picked, pasted, and their files on disk.
//

import SwiftUI
import UIKit
import PhotosUI

extension ChatViewModel {

    // MARK: - Photo Handling

    func loadSelectedPhoto(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                presentImportError(L10n.text("This photo couldn't be loaded. Try a different one."))
                return
            }

            // One normalizer for every way a picture enters the app. The
            // old inline resize used the screen's scale, so "1024" was a
            // 3072-pixel bitmap on a 3x phone - nine times the pixels the
            // model ever sees, cached, drawn and written to disk as such.
            let processedImage = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let image = UIImage(data: data) else { return nil }
                return ImageNormalizer.attachment(image)
            }.value

            if let image = processedImage {
                pendingImage = image
                pendingImageId = UUID()
            } else {
                presentImportError(L10n.text("This photo couldn't be read. Try a different one."))
            }
        } catch {
            presentImportError(L10n.text("Couldn't load the photo: \(error.localizedDescription)"))
        }
    }

    /// The image on the pasteboard, through the same normalizer as a
    /// picked photo.
    func pasteImage() async {
        guard let pasted = UIPasteboard.general.image else {
            presentImportError(L10n.text("This photo couldn't be read. Try a different one."))
            return
        }
        let processed = await Task.detached(priority: .userInitiated) {
            ImageNormalizer.attachment(pasted)
        }.value
        pendingImage = processed
        pendingImageId = UUID()
    }

    // MARK: - Image Storage

    func saveImage(_ image: UIImage, withId id: UUID) {
        guard let data = ImageNormalizer.upright(image).jpegData(compressionQuality: 0.8) else { return }
        // The folder is created on demand: "Clear All Conversations" used to
        // remove it, after which every photo attached until the next launch
        // was silently never written and vanished on relaunch.
        let path = ConversationManager.imagePath(for: id)
        try? FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        // Protected at rest: an attached photo can be a medical result or a
        // document, and should not be readable while the device is locked.
        do {
            try data.write(to: path, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            presentImportError(L10n.text("Couldn't save the photo: \(error.localizedDescription)"))
        }
    }

    func getImagePath(for id: UUID) -> URL? {
        ConversationManager.imagePath(for: id)
    }
}
