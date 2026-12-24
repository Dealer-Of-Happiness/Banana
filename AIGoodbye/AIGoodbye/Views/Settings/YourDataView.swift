//
//  YourDataView.swift
//  AIGoodbye
//
//  "Your Data": everything about moving and protecting what the user
//  created, in one place and in plain words. Make an encrypted backup,
//  restore one, see how much room each kind of data takes, switch iCloud
//  sync on or off, delete all chats, delete everything.
//
//  The screen never does anything irreversible without saying first what
//  will happen, and after a failure it says what state things are in.
//
//  Each part opens with one sentence and keeps the rest behind "How It
//  Works": the explanations used to stand under every section as footers
//  of five and six lines, and the screen read as a wall of grey
//  (docs-internal/DESIGN_AUDIT.md, C-15, C-16).
//

import SwiftUI
import UniformTypeIdentifiers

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
    @State private var showDeleteChats = false
    @State private var showDeleteEverything = false
    @State private var showTurnOffSync = false
    @State private var isChangingSync = false
    @State private var isDeleting = false
    @State private var notice: String?
    @State private var showsBackupDetails = false
    @State private var showsSyncDetails = false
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
        .navigationTitle("Your Data")
        .dsFittedBarTitle("Your Data")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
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
            Text("Your Data"),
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

    /// The rest of an explanation, closed until it is asked for.
    private func howItWorks(_ isExpanded: Binding<Bool>, _ text: Text) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            text
                .dsText(.detail)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text("How It Works")
                .dsText(.body)
                .settingsDisclosureWords()
        }
    }

    // MARK: Backup

    private var backupSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Text("One encrypted file with everything you created. Only your passphrase opens it.")
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)

                SettingsFigureRow("Last backup", value: lastBackup?.aigFormatted(date: .abbreviated, time: .shortened) ?? L10n.text("Never"))

                // Side by side while they fit; in long languages and at
                // large text sizes the second goes under the first.
                DSFlow {
                    Button("Back Up Now") { showBackup = true }
                        .buttonStyle(.dsPrimary(.compact))
                    Button("Restore") { showRestorePicker = true }
                        .buttonStyle(.dsSecondary(.compact))
                        // The one word is enough beside "Back Up Now";
                        // alone, as VoiceOver reads it, it needs its object.
                        .accessibilityLabel(Text("Restore from a Backup"))
                }
            }
            .padding(.vertical, DS.Space.xs)

            howItWorks($showsBackupDetails, Text("A backup is one file with everything you created: chats with their pictures and documents, projects, memory, personas, your library, recordings and settings. It is encrypted with a passphrase only you know. AI models are not included; they can be downloaded again."))
        } header: {
            Text("Backup")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            SettingsSwitchRow(
                "iCloud Sync",
                systemImage: "arrow.triangle.2.circlepath.icloud",
                tint: .accent,
                detail: Text("Keeps your chats, projects, memory, personas and library the same on all your devices, end-to-end encrypted. Off unless you turn it on."),
                detailBelow: true,
                isOn: Binding(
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
                )
            )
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

            syncStatus

            if sync.isEnabled {
                Button {
                    Task { await sync.syncNow(fullScan: true) }
                } label: {
                    DSSettingsRow("Sync Now", systemImage: "arrow.clockwise")
                }
                .disabled(sync.status == .syncing)
            }

            howItWorks($showsSyncDetails, Text("Your chats, projects, memory, personas and library are encrypted on this device, with a key kept in your iCloud Keychain, and only then stored in your iCloud Drive. Apple cannot read them, and neither can we. Private chats, recordings and settings are not synced."))
        } header: {
            Text("iCloud Sync")
                .foregroundStyle(DS.Palette.textSecondary)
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

    /// One row under the switch: why it cannot be turned on, or what sync
    /// is doing. Something the user has to act on, or that stops sync, is
    /// a banner; "Up to date" is a quiet line.
    @ViewBuilder
    private var syncStatus: some View {
        if !sync.isEnabled, let cloud, cloud != .available {
            if let text = Self.explanation(of: cloud) { banner(.warning, text) }
        } else {
            switch sync.status {
            case .off:
                EmptyView()
            case .unavailable(let reason):
                if let text = Self.explanation(of: reason) { banner(.warning, text) }
            case .syncing:
                DSLoadingRow("Syncing...")
            case .upToDate(let date):
                Text(verbatim: L10n.text("Up to date. Last synced \(date.aigFormatted(date: .abbreviated, time: .shortened))."))
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            case .waitingForKey:
                banner(.info, L10n.text("Waiting for the key from your iCloud Keychain. It arrives by itself once iCloud Keychain is on for this device. Until then nothing here is changed or uploaded."))
            case .waitingForCloud:
                banner(.info, L10n.text("Waiting for iCloud. Sync continues by itself when iCloud can be reached."))
            case .stoppedFromAnotherDevice:
                banner(.warning, L10n.text("Sync was turned off from another device and the copy in iCloud was removed. Everything on this device is still here."))
            case .localDataUnreadable:
                banner(.error, L10n.text("Some of your data on this device couldn't be read, so nothing was synced. Restart the app and try again."))
            case .failed:
                banner(.warning, L10n.text("The last sync couldn't finish. It will try again by itself."))
            }
        }
    }

    private func banner(_ kind: DSBanner.Kind, _ text: String) -> some View {
        DSBanner(kind, message: Text(verbatim: text))
            .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
    }

    /// Why sync cannot be turned on, with where to put it right in the
    /// device's own words: a Mac has System Settings, not "the Settings app".
    private static func explanation(of availability: CloudAvailability) -> String? {
        switch availability {
        case .available:
            return nil
        case .notSignedIn:
            return DeviceCapability.isMac
                ? L10n.text("This Mac is not signed in to iCloud, so sync can't be turned on. Sign in to iCloud in System Settings first.")
                : L10n.text("This device is not signed in to iCloud, so sync can't be turned on. Sign in to iCloud in the Settings app first.")
        case .containerUnavailable:
            return DeviceCapability.isMac
                ? L10n.text("iCloud Drive isn't available to AiGoodbye on this Mac, so sync can't be turned on. Check that iCloud Drive is on in System Settings.")
                : L10n.text("iCloud Drive isn't available to AiGoodbye on this device, so sync can't be turned on. Check that iCloud Drive is on in the Settings app.")
        }
    }

    // MARK: Storage

    private var storageSection: some View {
        Section {
            storageRow("Chats", "bubble.left.and.bubble.right", usage?.conversations)
            storageRow("Pictures", "photo", usage?.pictures)
            storageRow("Documents", "doc.text", usage?.documents)
            storageRow("Memory and projects", "brain.head.profile", usage?.memory)
            storageRow("Recordings", "waveform", usage?.recordings)
            storageRow("AI models", "cpu", usage?.models)
        } header: {
            Text("Storage on This Device")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("AI models are the largest part and are never included in a backup or in sync. Manage them under Model in Settings.")
                .dsText(.support)
        }
    }

    private func storageRow(_ title: LocalizedStringKey, _ symbol: String, _ bytes: Int64?) -> some View {
        SettingsValueRow(title, systemImage: symbol, value: bytes.map { Text(verbatim: AIModel.formattedBytes($0)) })
    }

    // MARK: Deleting

    /// The two ways to delete, together and at the end. "Clear All
    /// Conversations" used to be on the Settings list, under another name
    /// and a screen away from "Delete everything".
    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                showDeleteChats = true
            } label: {
                DSSettingsRow("Delete All Chats", systemImage: "bubble.left.and.bubble.right", tint: .danger)
            }
            .disabled(isDeleting)
            .confirmationDialog(
                "Delete All Chats?",
                isPresented: $showDeleteChats,
                titleVisibility: .visible
            ) {
                Button("Delete All", role: .destructive) { deleteAllChats() }
                Button("Cancel", role: .cancel) {}
            } message: {
                // Projects go with their chats (`clearAllData`); this said
                // "chats and folders" long after folders became projects.
                // With sync on, the same happens on the other devices.
                if sync.isEnabled {
                    Text("This permanently deletes all your chats and projects, with their pictures, documents and notes. Memory, personas, your library and recordings stay. iCloud sync is on, so they are deleted on your other devices too. This cannot be undone.")
                } else {
                    Text("This permanently deletes all your chats and projects, with their pictures, documents and notes. Memory, personas, your library and recordings stay. This cannot be undone.")
                }
            }

            Button(role: .destructive) {
                showDeleteEverything = true
            } label: {
                if isDeleting {
                    DSLoadingRow("Deleting...")
                } else {
                    DSSettingsRow("Delete Everything", systemImage: "trash", tint: .danger)
                }
            }
            .disabled(isDeleting)
            .confirmationDialog(
                "Delete Everything?",
                isPresented: $showDeleteEverything,
                titleVisibility: .visible
            ) {
                if sync.isEnabled {
                    Button("Delete from this device", role: .destructive) { deleteEverything(alsoFromCloud: false) }
                    Button("Delete from this device and iCloud", role: .destructive) { deleteEverything(alsoFromCloud: true) }
                } else {
                    Button("Delete Everything", role: .destructive) { deleteEverything(alsoFromCloud: false) }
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
                .dsText(.support)
        }
    }

    private func deleteAllChats() {
        isDeleting = true
        // Stop and detach the chat on screen BEFORE the store is emptied: a
        // finalizer or a re-render touching a deleted SwiftData model traps.
        Task { @MainActor in
            await appState.chatViewModel.stopGenerationAndWait()
            appState.chatViewModel.loadConversation(nil)
            appState.currentConversation = nil
            appState.conversationManager.clearAllData()
            appState.engine.resetSessions()
            isDeleting = false
            await refresh()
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
                        DSSheetHeader(
                            systemImage: "checkmark",
                            title: Text("Backup saved."),
                            message: Text("Keep the file and the passphrase in a safe place. Without the passphrase nobody can open the backup, not even you.")
                        )
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                } else {
                    Section {
                        DSSheetHeader(
                            systemImage: "lock.doc",
                            title: Text("Back Up"),
                            message: Text("One encrypted file with everything you created. When it is ready you choose where to save it.")
                        )
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                    passphraseSection
                    if estimate.audioFiles > 0 { audioSection }
                    startSection
                }
            }
            // The button is a row under the fields, behind the keyboard
            // while typing: scrolling to it puts the keyboard away.
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Backup")
            .dsFittedBarTitle("Backup")
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The system's close button, for leaving before and after:
                // this was the word "Cancel" in a capsule, a fifth way to
                // leave a sheet. Not while the file is being written.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { close() }
                        .disabled(isWorking)
                }
            }
            // On a Mac a sheet does not inherit the window's control
            // styles (no effect on iOS).
            .macControlStyles()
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
                    .font(DS.TextRole.support.font)
                    .foregroundStyle(DS.Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // The one thing that cannot be put right afterwards, where it
            // is read before typing and not in a footer after it.
            DSBanner(.warning, message: Text("The backup is encrypted with this passphrase. There is no way to reset it: if you forget it, the backup cannot be opened by anyone."))
                .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
        } header: {
            Text("Passphrase")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    private var audioSection: some View {
        Section {
            SettingsSwitchRow(
                "Include Recorded Audio",
                systemImage: "waveform",
                // The size on a line of its own: a figure and a sentence
                // joined by a full stop read wrongly in Japanese and Chinese.
                detail: Text(verbatim: AIModel.formattedBytes(estimate.audioBytes) + "\n"
                             + L10n.text("Transcripts and summaries of recordings are always included. The audio itself is large, so it is only included if you turn this on.")),
                detailBelow: true,
                isOn: $includeAudio
            )
            .disabled(isWorking)
        }
    }

    private var startSection: some View {
        Section {
            VStack(spacing: DS.Space.m) {
                if isWorking {
                    DSProgressRow(
                        title: Text("Creating the backup. Keep the app open."),
                        detail: Text(verbatim: (backup.progress?.fraction ?? 0).formatted(.percent.precision(.fractionLength(0)))),
                        progress: backup.progress?.fraction ?? 0
                    )
                } else {
                    // The sheet's one main action, under the form; it was
                    // a list row with an icon.
                    Button("Create Backup") { start() }
                        .buttonStyle(.dsPrimary)
                        .disabled(!canStart)
                }
                if let errorText {
                    DSBanner(.error, message: Text(verbatim: errorText))
                }
            }
            // In a row of the form, not on the page behind it: there a
            // disabled button's fill is the page's own grey.
            .padding(.vertical, DS.Space.xs)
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
                    passphraseSections
                case .contents(let manifest):
                    contentsSection(manifest)
                    restoreSection
                case .done(let summary):
                    doneSections(summary)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            // The row's own name as the title: the one word "Restore" is
            // a command on the button and reads as one in a title.
            .navigationTitle("Restore from a Backup")
            .dsFittedBarTitle("Restore from a Backup")
            // Solid once the text is large: see `dsSolidBar`.
            .dsSolidBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // As in the backup sheet: the system's close button, not
                // while a restore is running.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(isWorking)
                }
            }
            // On a Mac a sheet does not inherit the window's control
            // styles (no effect on iOS).
            .macControlStyles()
            .interactiveDismissDisabled(isWorking)
            // A file from the Files app can only be read while this is held.
            .onAppear { hasAccess = file.startAccessingSecurityScopedResource() }
            .onDisappear { if hasAccess { file.stopAccessingSecurityScopedResource() } }
        }
    }

    @ViewBuilder
    private var passphraseSections: some View {
        Section {
            DSSheetHeader(
                systemImage: "arrow.counterclockwise",
                title: Text("Restore from a Backup"),
                message: Text(verbatim: file.lastPathComponent)
            )
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }

        Section {
            SecureField(L10n.text("Passphrase"), text: $passphrase)
                .accessibilityLabel(Text("Passphrase"))
                .onSubmit { open() }
        } footer: {
            Text("The whole file is checked before anything is restored. Nothing on this device changes until you choose how to restore.")
                .dsText(.support)
        }

        Section {
            VStack(spacing: DS.Space.m) {
                if isWorking {
                    DSLoadingRow(text: Text("Checking the backup..."))
                } else {
                    Button("Open Backup") { open() }
                        .buttonStyle(.dsPrimary)
                        .disabled(passphrase.isEmpty)
                }
                errorBanner
            }
            .padding(.vertical, DS.Space.xs)
        }
    }

    private func contentsSection(_ manifest: BackupManifest) -> some View {
        Section {
            SettingsFigureRow("Made on", value: manifest.createdAt.aigFormatted(date: .abbreviated, time: .shortened))
            SettingsFigureRow("App version", value: manifest.appVersion)
            SettingsFigureRow("Chats", value: String(manifest.conversations))
            SettingsFigureRow("Messages", value: String(manifest.messages))
            SettingsFigureRow("Projects", value: String(manifest.projects))
            SettingsFigureRow("Remembered facts", value: String(manifest.memoryFacts))
            SettingsFigureRow("Personas", value: String(manifest.personas))
            SettingsFigureRow("Library documents", value: String(manifest.libraryDocuments))
            SettingsFigureRow("Pictures", value: String(manifest.pictures))
            SettingsFigureRow("Documents", value: String(manifest.documents))
            SettingsFigureRow("Recordings", value: String(manifest.recordings))
            SettingsFigureRow("Recorded audio", value: manifest.includesAudio
                      ? AIModel.formattedBytes(manifest.audioBytes)
                      : L10n.text("Not included"))
        } header: {
            Text("In this backup")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    private var restoreSection: some View {
        Section {
            VStack(spacing: DS.Space.m) {
                if isWorking {
                    DSLoadingRow(text: Text(verbatim: progressText))
                } else {
                    // Merge loses nothing, so it is the main action;
                    // Replace asks first, so it is tinted, not solid.
                    Button("Merge with What Is Here") { restore(.merge) }
                        .buttonStyle(.dsPrimary)
                    Button("Replace Everything Here") { showReplaceConfirmation = true }
                        .buttonStyle(.dsDestructive(solid: false))
                        .confirmationDialog(
                            "Replace everything on this device?",
                            isPresented: $showReplaceConfirmation,
                            titleVisibility: .visible
                        ) {
                            Button("Replace Everything Here", role: .destructive) { restore(.replace) }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            if syncIsOn {
                                Text("Afterwards this device holds exactly what the backup holds; anything else is deleted. iCloud sync is on, so your other devices will change in the same way.")
                            } else {
                                Text("Afterwards this device holds exactly what the backup holds; anything else is deleted. A safety copy is made first and put back if the restore can't be finished.")
                            }
                        }
                }
                errorBanner
            }
            .padding(.vertical, DS.Space.xs)
        } header: {
            Text("How to restore")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Merge keeps everything that is on this device and adds what the backup has. Where both have the same item the newer one is kept, and a chat that was continued on both sides keeps both continuations. Replace makes this device match the backup.")
                .dsText(.support)
        }
    }

    @ViewBuilder
    private func doneSections(_ summary: BackupService.RestoreSummary) -> some View {
        Section {
            DSSheetHeader(systemImage: "checkmark", title: Text("Restore finished."))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
        Section {
            SettingsFigureRow("Added", value: String(summary.added))
            SettingsFigureRow("Updated", value: String(summary.updated))
            SettingsFigureRow("Removed", value: String(summary.removed))
            SettingsFigureRow("Already the same", value: String(summary.unchanged))
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let errorText {
            DSBanner(.error, message: Text(verbatim: errorText))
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
