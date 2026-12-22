//
//  YourDataView.swift
//  AIGoodbye
//
//  "Your data": everything about moving and protecting what the user
//  created, in one place and in plain words. Make an encrypted backup,
//  restore one, see how much room each kind of data takes, switch iCloud
//  sync on or off, delete everything.
//
//  The screen never does anything irreversible without saying first what
//  will happen, and after a failure it says what state things are in.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - The row in Settings

/// The one row Settings shows for this screen.
struct YourDataSection: View {
    var body: some View {
        Section {
            NavigationLink {
                YourDataView()
            } label: {
                Label("Your data", systemImage: "externaldrive")
            }
        } header: {
            Text("Your data")
        } footer: {
            Text("Back up, restore, sync between your devices, or delete everything.")
        }
    }
}

// MARK: - The screen

struct YourDataView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var sync = SyncCoordinator.shared

    @State private var usage: StorageUsage?
    @State private var lastBackup: Date?
    @State private var cloud: CloudAvailability?

    @State private var showBackup = false
    @State private var showRestorePicker = false
    @State private var pickedBackup: PickedBackup?
    @State private var showDeleteEverything = false
    @State private var showTurnOffSync = false
    @State private var isChangingSync = false
    @State private var isDeleting = false
    @State private var notice: String?
    #if DEBUG
    @State private var didOfferDebugFile = false
    #endif

    private var backup: BackupService { UserDataServices.backup(for: appState) }

    var body: some View {
        Form {
            backupSection
            syncSection
            storageSection
            deleteSection
        }
        .navigationTitle("Your data")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .sheet(isPresented: $showBackup, onDismiss: { Task { await refresh() } }) {
            BackupSheet(backup: backup)
        }
        .sheet(item: $pickedBackup, onDismiss: { Task { await refresh() } }) { picked in
            RestoreSheet(backup: backup, file: picked.url, syncIsOn: sync.isEnabled)
                .environmentObject(appState)
        }
        .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { pickedBackup = PickedBackup(url: url) }
        }
        .alert(
            Text("Your data"),
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: notice ?? "")
        }
    }

    private func refresh() async {
        lastBackup = backup.lastBackupDate
        cloud = await sync.availability()
        usage = await backup.stores.storageUsage()
        #if DEBUG
        // UI tests and screenshots: go straight to restoring this file,
        // as if it had been picked in the Files app (AIG_RESTORE_FILE).
        if !didOfferDebugFile, let path = ProcessInfo.processInfo.environment["AIG_RESTORE_FILE"], !path.isEmpty {
            didOfferDebugFile = true
            pickedBackup = PickedBackup(url: URL(fileURLWithPath: path))
        }
        #endif
    }

    // MARK: Backup

    private var backupSection: some View {
        Section {
            Button {
                showBackup = true
            } label: {
                Label("Back up now", systemImage: "lock.doc")
            }

            Button {
                showRestorePicker = true
            } label: {
                Label("Restore from a backup", systemImage: "arrow.counterclockwise")
            }

            LabeledContent {
                Text(verbatim: lastBackup?.aigFormatted(date: .abbreviated, time: .shortened) ?? L10n.text("Never"))
            } label: {
                Text("Last backup")
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("A backup is one file with everything you created: chats with their pictures and documents, projects, memory, personas, your library, recordings and settings. It is encrypted with a passphrase only you know. AI models are not included; they can be downloaded again.")
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { sync.isEnabled },
                set: { wanted in
                    if wanted {
                        isChangingSync = true
                        Task {
                            await sync.turnOn()
                            cloud = await sync.availability()
                            isChangingSync = false
                        }
                    } else {
                        showTurnOffSync = true
                    }
                }
            )) {
                Label("iCloud sync", systemImage: "arrow.triangle.2.circlepath.icloud")
            }
            // Can be switched off at any time; on only when iCloud is there.
            .disabled(isChangingSync || (!sync.isEnabled && cloud != nil && cloud != .available))
            .confirmationDialog(
                "Turn off iCloud sync?",
                isPresented: $showTurnOffSync,
                titleVisibility: .visible
            ) {
                Button("Keep the copy in iCloud") { turnOffSync(removeCloudCopy: false) }
                Button("Remove the copy from iCloud", role: .destructive) { turnOffSync(removeCloudCopy: true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Everything stays on this device. Removing the copy from iCloud also turns sync off on your other devices; they keep their data too.")
            }

            if let text = syncStatusText {
                Text(verbatim: text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if sync.isEnabled {
                Button {
                    Task { await sync.syncNow(fullScan: true) }
                } label: {
                    Label("Sync now", systemImage: "arrow.clockwise")
                }
                .disabled(sync.status == .syncing)
            }
        } header: {
            Text("iCloud sync")
        } footer: {
            Text("Off unless you turn it on. Your chats, projects, memory, personas and library are encrypted on this device, with a key kept in your iCloud Keychain, and only then stored in your iCloud Drive. Apple cannot read them, and neither can we. Incognito chats, recordings and settings are not synced.")
        }
    }

    private func turnOffSync(removeCloudCopy: Bool) {
        isChangingSync = true
        Task {
            let done = await sync.turnOff(removeCloudCopy: removeCloudCopy)
            isChangingSync = false
            if !done {
                notice = L10n.text("The copy in iCloud couldn't be removed right now, so sync is still on. Try again when iCloud can be reached.")
            }
        }
    }

    /// One line under the switch: why it cannot be turned on, or what sync
    /// is doing.
    private var syncStatusText: String? {
        if !sync.isEnabled, let cloud, cloud != .available {
            return Self.explanation(of: cloud)
        }
        switch sync.status {
        case .off:
            return nil
        case .unavailable(let reason):
            return Self.explanation(of: reason)
        case .syncing:
            return L10n.text("Syncing...")
        case .upToDate(let date):
            let time = date.aigFormatted(date: .abbreviated, time: .shortened)
            return L10n.text("Up to date. Last synced \(time).")
        case .waitingForKey:
            return L10n.text("Waiting for the key from your iCloud Keychain. It arrives by itself once iCloud Keychain is on for this device. Until then nothing here is changed or uploaded.")
        case .waitingForCloud:
            return L10n.text("Waiting for iCloud. Sync continues by itself when iCloud can be reached.")
        case .stoppedFromAnotherDevice:
            return L10n.text("Sync was turned off from another device and the copy in iCloud was removed. Everything on this device is still here.")
        case .localDataUnreadable:
            return L10n.text("Some of your data on this device couldn't be read, so nothing was synced. Restart the app and try again.")
        case .failed:
            return L10n.text("The last sync couldn't finish. It will try again by itself.")
        }
    }

    private static func explanation(of availability: CloudAvailability) -> String? {
        switch availability {
        case .available:
            return nil
        case .notSignedIn:
            return L10n.text("This device is not signed in to iCloud, so sync can't be turned on. Sign in to iCloud in the Settings app first.")
        case .containerUnavailable:
            return L10n.text("iCloud Drive isn't available to AiGoodbye on this device, so sync can't be turned on. Check that iCloud Drive is on in the Settings app.")
        }
    }

    // MARK: Storage

    private var storageSection: some View {
        Section {
            storageRow("Conversations", "bubble.left.and.bubble.right", usage?.conversations)
            storageRow("Pictures", "photo", usage?.pictures)
            storageRow("Documents", "doc.text", usage?.documents)
            storageRow("Memory and projects", "brain.head.profile", usage?.memory)
            storageRow("Recordings", "waveform", usage?.recordings)
            storageRow("AI models", "cpu", usage?.models)
        } header: {
            Text("Storage on this device")
        } footer: {
            Text("AI models are the largest part and are never included in a backup or in sync. Manage them under AI Model in Settings.")
        }
    }

    private func storageRow(_ title: LocalizedStringKey, _ symbol: String, _ bytes: Int64?) -> some View {
        LabeledContent {
            if let bytes {
                Text(verbatim: AIModel.formattedBytes(bytes))
                    .monospacedDigit()
            } else {
                ProgressView()
                    .accessibilityLabel(Text("Calculating"))
            }
        } label: {
            Label(title, systemImage: symbol)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Delete everything

    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                showDeleteEverything = true
            } label: {
                if isDeleting {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Deleting...")
                    }
                } else {
                    Label("Delete everything", systemImage: "trash")
                }
            }
            .disabled(isDeleting)
            .confirmationDialog(
                "Delete everything?",
                isPresented: $showDeleteEverything,
                titleVisibility: .visible
            ) {
                if sync.isEnabled {
                    Button("Delete from this device", role: .destructive) { deleteEverything(alsoFromCloud: false) }
                    Button("Delete from this device and iCloud", role: .destructive) { deleteEverything(alsoFromCloud: true) }
                } else {
                    Button("Delete everything", role: .destructive) { deleteEverything(alsoFromCloud: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if sync.isEnabled {
                    Text("This permanently deletes all chats, pictures, documents, projects, memory, personas, your library and recordings from this device. iCloud sync is turned off first, so your other devices keep their data. This cannot be undone.")
                } else {
                    Text("This permanently deletes all chats, pictures, documents, projects, memory, personas, your library and recordings from this device. Settings and downloaded AI models stay. This cannot be undone.")
                }
            }
        } footer: {
            Text("Make a backup first if there is anything you may want back.")
        }
    }

    private func deleteEverything(alsoFromCloud: Bool) {
        isDeleting = true
        Task {
            // Stop and detach the chat on screen before its conversation is
            // deleted: a view still showing a deleted message traps.
            await appState.chatViewModel.stopGenerationAndWait()
            appState.chatViewModel.loadConversation(nil)
            appState.currentConversation = nil
            if sync.isEnabled {
                // Off first: deleting here must not delete on the other
                // devices through sync.
                let done = await sync.turnOff(removeCloudCopy: alsoFromCloud)
                guard done else {
                    isDeleting = false
                    notice = L10n.text("The copy in iCloud couldn't be removed right now, so nothing was deleted. Try again when iCloud can be reached.")
                    return
                }
            }
            await backup.deleteEverything()
            appState.engine.resetSessions()
            isDeleting = false
            await refresh()
        }
    }
}

/// A backup file the user picked, for `.sheet(item:)`.
private struct PickedBackup: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Making a backup

private struct BackupSheet: View {
    @ObservedObject var backup: BackupService
    @Environment(\.dismiss) private var dismiss

    @State private var passphrase = ""
    @State private var repeated = ""
    @State private var includeAudio = false
    @State private var estimate = BackupService.Estimate()
    @State private var isWorking = false
    @State private var finishedFile: URL?
    @State private var showMover = false
    @State private var saved = false
    @State private var errorText: String?

    private var passphraseProblem: String? {
        if passphrase.isEmpty { return nil }
        if !BackupPassphrase.isAcceptable(passphrase) {
            return L10n.text("Use a passphrase of at least \(String(BackupPassphrase.minimumLength)) characters.")
        }
        if !repeated.isEmpty, repeated != passphrase { return L10n.text("The two passphrases are not the same.") }
        return nil
    }

    private var canStart: Bool {
        BackupPassphrase.isAcceptable(passphrase) && passphrase == repeated && !isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                if saved {
                    Section {
                        Label {
                            Text("Backup saved.")
                        } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    } footer: {
                        Text("Keep the file and the passphrase in a safe place. Without the passphrase nobody can open the backup, not even you.")
                    }
                } else {
                    passphraseSection
                    if estimate.audioFiles > 0 { audioSection }
                    startSection
                }
            }
            .navigationTitle("Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved ? L10n.text("Done") : L10n.text("Cancel")) { close() }
                        .disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            .onAppear { estimate = backup.estimate() }
            .fileMover(isPresented: $showMover, file: finishedFile) { result in
                switch result {
                case .success:
                    saved = true
                    finishedFile = nil
                case .failure:
                    errorText = L10n.text("The backup wasn't saved. You can try again.")
                    discardFile()
                }
            } onCancellation: {
                errorText = L10n.text("The backup wasn't saved. You can try again.")
                discardFile()
            }
        }
    }

    private var passphraseSection: some View {
        Section {
            // No content type on purpose: this is not the password of an
            // account, and the system's offer to invent and store one would
            // cover the field of a passphrase the user has to know.
            SecureField(L10n.text("Passphrase"), text: $passphrase)
                .accessibilityLabel(Text("Passphrase"))
            SecureField(L10n.text("Repeat the passphrase"), text: $repeated)
                .accessibilityLabel(Text("Repeat the passphrase"))
            if let passphraseProblem {
                Text(verbatim: passphraseProblem)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Passphrase")
        } footer: {
            Text("The backup is encrypted with this passphrase. There is no way to reset it: if you forget it, the backup cannot be opened by anyone.")
        }
    }

    private var audioSection: some View {
        Section {
            Toggle(isOn: $includeAudio) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include recorded audio")
                    Text(verbatim: AIModel.formattedBytes(estimate.audioBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(isWorking)
        } footer: {
            Text("Transcripts and summaries of recordings are always included. The audio itself is large, so it is only included if you turn this on.")
        }
    }

    private var startSection: some View {
        Section {
            if isWorking {
                HStack(spacing: 12) {
                    ProgressView(value: backup.progress?.fraction ?? 0)
                        .accessibilityLabel(Text("Creating the backup. Keep the app open."))
                    Text(verbatim: (backup.progress?.fraction ?? 0).formatted(.percent.precision(.fractionLength(0))))
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Text("Creating the backup. Keep the app open.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    start()
                } label: {
                    Label("Create backup", systemImage: "lock.doc")
                }
                .disabled(!canStart)
            }
            if let errorText {
                Text(verbatim: errorText)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } footer: {
            Text("When the backup is ready you choose where to save it: on this device, in iCloud Drive, or on any other place the Files app offers.")
        }
    }

    private func start() {
        errorText = nil
        isWorking = true
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(BackupService.suggestedFileName())
        Task {
            do {
                try await backup.export(to: url, passphrase: passphrase, includeAudio: includeAudio)
                finishedFile = url
                showMover = true
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func discardFile() {
        if let finishedFile { try? FileManager.default.removeItem(at: finishedFile) }
        finishedFile = nil
    }

    private func close() {
        discardFile()
        dismiss()
    }
}

// MARK: - Restoring a backup

private struct RestoreSheet: View {
    @ObservedObject var backup: BackupService
    let file: URL
    let syncIsOn: Bool
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable {
        case passphrase
        case contents(BackupManifest)
        case done(BackupService.RestoreSummary)
    }

    @State private var step = Step.passphrase
    @State private var passphrase = ""
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var showReplaceConfirmation = false
    @State private var hasAccess = false

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case .passphrase:
                    passphraseSection
                case .contents(let manifest):
                    contentsSection(manifest)
                    restoreSection
                case .done(let summary):
                    doneSection(summary)
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? L10n.text("Done") : L10n.text("Cancel")) { dismiss() }
                        .disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            // A file from the Files app can only be read while this is held.
            .onAppear { hasAccess = file.startAccessingSecurityScopedResource() }
            .onDisappear { if hasAccess { file.stopAccessingSecurityScopedResource() } }
        }
    }

    private var isDone: Bool {
        if case .done = step { return true }
        return false
    }

    private var passphraseSection: some View {
        Section {
            LabeledContent {
                Text(verbatim: file.lastPathComponent)
                    .lineLimit(2)
            } label: {
                Text("File")
            }
            SecureField(L10n.text("Passphrase"), text: $passphrase)
                .accessibilityLabel(Text("Passphrase"))
                .onSubmit { open() }
            if isWorking {
                workingRow(L10n.text("Checking the backup..."))
            } else {
                Button {
                    open()
                } label: {
                    Label("Open backup", systemImage: "lock.open")
                }
                .disabled(passphrase.isEmpty)
            }
            errorRow
        } footer: {
            Text("The whole file is checked before anything is restored. Nothing on this device changes until you choose how to restore.")
        }
    }

    private func contentsSection(_ manifest: BackupManifest) -> some View {
        Section {
            countRow("Made on", manifest.createdAt.aigFormatted(date: .abbreviated, time: .shortened))
            countRow("App version", manifest.appVersion)
            countRow("Conversations", String(manifest.conversations))
            countRow("Messages", String(manifest.messages))
            countRow("Projects", String(manifest.projects))
            countRow("Remembered facts", String(manifest.memoryFacts))
            countRow("Personas", String(manifest.personas))
            countRow("Library documents", String(manifest.libraryDocuments))
            countRow("Pictures", String(manifest.pictures))
            countRow("Documents", String(manifest.documents))
            countRow("Recordings", String(manifest.recordings))
            countRow("Recorded audio", manifest.includesAudio
                     ? AIModel.formattedBytes(manifest.audioBytes)
                     : L10n.text("Not included"))
        } header: {
            Text("In this backup")
        }
    }

    private var restoreSection: some View {
        Section {
            if isWorking {
                workingRow(progressText)
            } else {
                Button {
                    restore(.merge)
                } label: {
                    Label("Merge with what is here", systemImage: "arrow.triangle.merge")
                }
                Button(role: .destructive) {
                    showReplaceConfirmation = true
                } label: {
                    Label("Replace everything here", systemImage: "arrow.2.squarepath")
                }
                .confirmationDialog(
                    "Replace everything on this device?",
                    isPresented: $showReplaceConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Replace everything here", role: .destructive) { restore(.replace) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if syncIsOn {
                        Text("Afterwards this device holds exactly what the backup holds; anything else is deleted. iCloud sync is on, so your other devices will change in the same way.")
                    } else {
                        Text("Afterwards this device holds exactly what the backup holds; anything else is deleted. A safety copy is made first and put back if the restore can't be finished.")
                    }
                }
            }
            errorRow
        } header: {
            Text("How to restore")
        } footer: {
            Text("Merge keeps everything that is on this device and adds what the backup has. Where both have the same item the newer one is kept, and a chat that was continued on both sides keeps both continuations. Replace makes this device match the backup.")
        }
    }

    private func doneSection(_ summary: BackupService.RestoreSummary) -> some View {
        Section {
            Label {
                Text("Restore finished.")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            countRow("Added", String(summary.added))
            countRow("Updated", String(summary.updated))
            countRow("Removed", String(summary.removed))
            countRow("Already the same", String(summary.unchanged))
        }
    }

    private func countRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
                .monospacedDigit()
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .combine)
    }

    private func workingRow(_ text: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(verbatim: text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var errorRow: some View {
        if let errorText {
            Text(verbatim: errorText)
                .font(.footnote)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var progressText: String {
        switch backup.progress?.phase {
        case .safetyCopy: return L10n.text("Making a safety copy of what is here...")
        case .puttingBack: return L10n.text("Putting everything back the way it was...")
        case .checking: return L10n.text("Checking the backup...")
        default: return L10n.text("Restoring. Keep the app open.")
        }
    }

    private func open() {
        guard !passphrase.isEmpty, !isWorking else { return }
        errorText = nil
        isWorking = true
        Task {
            do {
                step = .contents(try await backup.inspect(file, passphrase: passphrase))
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func restore(_ mode: BackupService.RestoreMode) {
        errorText = nil
        isWorking = true
        Task {
            // Stop and detach the chat on screen first: a restore rewrites
            // and deletes conversations, and a view still showing a deleted
            // message traps.
            await appState.chatViewModel.stopGenerationAndWait()
            appState.chatViewModel.loadConversation(nil)
            appState.currentConversation = nil
            do {
                step = .done(try await backup.restore(from: file, passphrase: passphrase, mode: mode))
            } catch {
                errorText = error.localizedDescription
            }
            appState.engine.resetSessions()
            isWorking = false
        }
    }
}

#Preview {
    NavigationStack {
        YourDataView()
            .environmentObject(AppState())
    }
}
