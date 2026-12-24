//
//  SettingsView.swift
//  AIGoodbye
//
//  Settings: five groups on a screen and a half. First the model and the
//  link to the user's other devices (both decide who answers), then what
//  makes the assistant theirs, how the app speaks and in which language,
//  where their data is and how it is kept, and the things looked for once.
//  Between the first and the second, one row without a heading: Send
//  Feedback, where it is seen without scrolling (see `FeedbackSection`).
//
//  Every row is a `DSSettingsRow`, so all of them share one leading edge
//  and show their current value at the trailing one. Sliders, switches
//  with something to explain and the explanations themselves live on the
//  screens the rows lead to (docs-internal/DESIGN_AUDIT.md, C-01 to C-09):
//  the list had grown to eleven sections and nine footers.
//
//  Presented by SideMenuView inside a NavigationStack sheet.
//

import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            ModelSection(engine: appState.engine)
            FeedbackSection()
            AssistantSection()
            GeneralSection(settings: appState.settings, engine: appState.engine)
            PrivacyDataSection()
            AboutSection()
        }
        // On a Mac: buttons, menus and switches drawn as on iOS. A sheet does
        // not inherit these from the window presenting it (no effect on iOS).
        .macControlStyles()
        .navigationTitle("Settings")
        .dsFittedBarTitle("Settings")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
        // Every other sheet in the app has a way out in its bar; this is
        // the deepest screen and the only one that could be left by swipe
        // alone. The system's close button: nothing is confirmed here, so
        // not a checkmark.
        .toolbar { DSCloseToolbarItem { dismiss() } }
        #if DEBUG
        .navigationDestination(item: $debugScreen) { screen in
            screen.view(settings: appState.settings, engine: appState.engine)
        }
        .task {
            guard !didReadDebugScreen else { return }
            didReadDebugScreen = true
            guard let screen = ProcessInfo.processInfo.environment["AIG_SETTINGS_SCREEN"]
                .flatMap(SettingsDebugScreen.init(rawValue:)) else { return }
            // After the sheet has come up with the list in it, as a tap
            // would: pushed at once, a Mac sizes the sheet for the
            // pushed screen, which does not ask for the page size.
            try? await Task.sleep(for: .milliseconds(900))
            debugScreen = screen
        }
        #endif
    }

    #if DEBUG
    /// Screenshots and the Mac trial: Settings opens on one of its
    /// screens (AIG_SETTINGS_SCREEN=models, memory, ...), as if its row
    /// had been tapped. On a Mac nothing can tap a row for a picture
    /// (`MacDebugRemote` only opens Settings itself).
    @State private var debugScreen: SettingsDebugScreen?
    @State private var didReadDebugScreen = false
    #endif
}

#if DEBUG
private enum SettingsDebugScreen: String, Identifiable {
    case models, devices, personas, memory, library, voice, siri, advanced, privacy, data, about

    var id: String { rawValue }

    @MainActor @ViewBuilder
    func view(settings: SettingsManager, engine: ChatEngine) -> some View {
        switch self {
        case .models: ModelsSettingsView()
        case .devices: DevicesView()
        case .personas: PersonasView()
        case .memory: MemoryView()
        case .library: KnowledgeLibraryView()
        case .voice: VoiceAndSoundView(settings: settings)
        case .siri: SiriShortcutsView(settings: settings)
        case .advanced: AdvancedSettingsView(settings: settings, engine: engine)
        case .privacy: PrivacyCenterView()
        case .data: YourDataView()
        case .about: AboutView(showsFullText: false)
        }
    }
}
#endif

// MARK: - Model

/// Who answers: the model on this device, and whether a model on another
/// of the user's devices may. Alone at the top because everything else
/// follows from it.
private struct ModelSection: View {
    @ObservedObject var engine: ChatEngine
    @ObservedObject private var link = DeviceLink.shared

    /// The model that answers, or "Not Chosen" while the engine's choice
    /// is an Apple Intelligence that cannot run here: a new install on a
    /// device without it, before a model was chosen. The row said "Apple
    /// Intelligence" there, of a model that was not in use.
    private var modelInUse: Text {
        let model = engine.selectedModel
        if model.backend == .appleIntelligence, !engine.appleIntelligence.isAvailable {
            return Text("Not Chosen")
        }
        return Text(verbatim: model.name)
    }

    var body: some View {
        Section {
            NavigationLink {
                ModelsSettingsView()
            } label: {
                DSSettingsRow("Model", systemImage: "cpu", value: modelInUse)
            }
            // The UI tests find Settings by this row, whatever model is
            // chosen and whatever language the app is in.
            .accessibilityIdentifier("settings-model")
            .accessibilityHint(Text("Choose, download and remove models"))

            NavigationLink {
                DevicesView()
            } label: {
                DSSettingsRow(
                    "Devices",
                    systemImage: "laptopcomputer.and.iphone",
                    value: link.isSharing || link.usesOtherDevices ? Text("On") : Text("Off")
                )
            }
            .accessibilityIdentifier("settings-devices")
        }
    }
}

// MARK: - Assistant

private struct AssistantSection: View {
    @ObservedObject private var personas = PersonaStore.shared
    @ObservedObject private var memory = MemoryStore.shared
    @ObservedObject private var library = KnowledgeLibrary.shared

    private var memoryValue: String {
        memory.isEnabled
            ? L10n.text("\(String(memory.facts.count)) remembered")
            : L10n.text("Off")
    }

    var body: some View {
        Section {
            NavigationLink {
                PersonasView()
            } label: {
                DSSettingsRow(
                    "Personas",
                    systemImage: "theatermasks",
                    value: Text(verbatim: personas.selected?.name ?? L10n.text("General Assistant"))
                )
            }
            .accessibilityIdentifier("settings-personas")

            NavigationLink {
                MemoryView()
            } label: {
                DSSettingsRow("Memory", systemImage: "brain.head.profile", value: Text(verbatim: memoryValue))
            }
            .accessibilityIdentifier("settings-memory")

            NavigationLink {
                KnowledgeLibraryView()
            } label: {
                DSSettingsRow(
                    "Knowledge Library",
                    systemImage: "books.vertical",
                    // A count only when there is something to count.
                    value: library.documents.isEmpty
                        ? nil
                        : Text(verbatim: library.documents.count.formatted(.number.locale(L10n.locale)))
                )
            }
            .accessibilityIdentifier("settings-library")
        } header: {
            Text("Assistant")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}

// MARK: - General

private struct GeneralSection: View {
    @ObservedObject var settings: SettingsManager
    let engine: ChatEngine

    var body: some View {
        Section {
            NavigationLink {
                LanguageSettingsView(settings: settings)
            } label: {
                DSSettingsRow(
                    "Language",
                    systemImage: "globe",
                    tint: .neutral,
                    // "Automatic (match device)" was cut off beside the
                    // title; the row says the short of it and the list
                    // behind it the whole.
                    value: settings.appLanguage == .automatic
                        ? Text("Automatic")
                        : Text(verbatim: settings.appLanguage.displayName)
                )
            }
            .accessibilityIdentifier("settings-language")

            NavigationLink {
                VoiceAndSoundView(settings: settings)
            } label: {
                DSSettingsRow("Voice & Sound", systemImage: "speaker.wave.2", tint: .neutral)
            }
            .accessibilityIdentifier("settings-voice")

            NavigationLink {
                SiriShortcutsView(settings: settings)
            } label: {
                DSSettingsRow("Siri & Search", systemImage: "mic.circle", tint: .neutral)
            }
            .accessibilityIdentifier("settings-siri")

            NavigationLink {
                AdvancedSettingsView(settings: settings, engine: engine)
            } label: {
                DSSettingsRow("Advanced", systemImage: "slider.horizontal.3", tint: .neutral)
            }
            .accessibilityIdentifier("settings-advanced")
        } header: {
            Text("General")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}

/// The app's language, as a list of its own: the row in Settings shows
/// the current one, and the explanation is here, not under the row.
///
/// Choosing a language rebuilds the app's views in that language
/// (`LanguageAwareRoot`), which brings Settings back to its first screen;
/// the sheet itself stays open (`AppState.showSettings`).
private struct LanguageSettingsView: View {
    @ObservedObject var settings: SettingsManager
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section {
                ForEach(AppLanguage.pickerOrder) { language in
                    Button {
                        guard settings.appLanguage != language else { return }
                        settings.appLanguage = language
                        // The model is told which language to answer in
                        // when a session starts.
                        appState.engine.resetSessions()
                    } label: {
                        HStack(spacing: DS.Space.m) {
                            Text(verbatim: language.displayName)
                                .dsText(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            DSSelectionMark(isOn: settings.appLanguage == language)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(settings.appLanguage == language ? [.isSelected] : [])
                }
            } footer: {
                Text("Changes the app and the AI's answers. With Automatic, the app follows your device language and the AI replies in whatever language you write in.")
                    .dsText(.support)
            }
        }
        .navigationTitle("Language")
        .dsFittedBarTitle("Language")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Privacy & Data

private struct PrivacyDataSection: View {
    @ObservedObject private var lock = AppLock.shared
    @ObservedObject private var link = DeviceLink.shared
    /// Online lookup and iCloud sync as they are set: the footer names
    /// whichever is on.
    @ScreenTruth.Watching private var truth

    var body: some View {
        Section {
            NavigationLink {
                PrivacyCenterView()
            } label: {
                DSSettingsRow("Privacy Center", systemImage: "checkmark.shield", tint: .success)
            }
            .accessibilityIdentifier("settings-privacy")

            if lock.isAvailable {
                // Turning the lock OFF asks for the same authentication the
                // lock uses: otherwise anyone who reached Settings could
                // simply switch it off.
                Toggle(isOn: Binding(
                    get: { lock.isEnabled },
                    set: { wanted in
                        if wanted {
                            lock.isEnabled = true
                        } else {
                            Task { @MainActor in
                                if await lock.authenticateToChangeSetting() {
                                    lock.isEnabled = false
                                }
                            }
                        }
                    }
                )) {
                    DSSettingsRow(
                        title: Text(verbatim: L10n.text("Lock with \(lock.biometryName)")),
                        systemImage: "lock",
                        tint: .success
                    )
                }
                // At the largest text sizes the switch moves under the title.
                .toggleStyle(.dsAdaptive)
                .accessibilityHint(Text("When locked, your chats are hidden until you unlock the app."))
            }

            NavigationLink {
                YourDataView()
            } label: {
                DSSettingsRow("Your Data", systemImage: "externaldrive", tint: .success)
            }
            .accessibilityIdentifier("settings-your-data")
        } header: {
            Text("Privacy & Data")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            // The list's one footer. "Everything stays on this device" is
            // said while that is so; with iCloud sync, Online lookup or
            // the link to the user's devices on, the switch is named
            // instead (`ScreenTruth`).
            Text(verbatim: ScreenTruth.settingsFooter(ScreenTruth.settings(truth, link: link)))
                .dsText(.support)
        }
    }
}

// MARK: - Feedback

/// How to reach the developer, on the first screen of Settings on every
/// iPhone, the smallest included.
///
/// The 4.0 regrouping had made it the first row of About, the last
/// group: two screens down, after it had also left the side menu. The
/// owner's request stands that it be easy to find, so it is one row
/// under the model, without a heading or a footer (the old "Help"
/// section with its three lines of footer is what the regrouping was
/// right to remove). What the email contains is said to VoiceOver as the
/// hint and to everyone in the draft itself, before anything is sent.
private struct FeedbackSection: View {
    @State private var sendFeedback = false

    var body: some View {
        Section {
            Button {
                sendFeedback = true
            } label: {
                DSSettingsRow("Send Feedback", systemImage: "envelope", tint: .neutral)
            }
            .sendFeedback(isPresented: $sendFeedback)
            .accessibilityIdentifier("settings-feedback")
            .accessibilityLabel(Text("Send Feedback"))
            .accessibilityHint(Text("Opens an email with your device and app version filled in. Your chats are never included."))
        }
    }
}

// MARK: - About

/// Looked for once: what the app is.
private struct AboutSection: View {
    private let appVersion =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// The build number, so a support email can say exactly which build.
    private let buildNumber =
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

    var body: some View {
        Section {
            NavigationLink {
                AboutView(showsFullText: false)
            } label: {
                DSSettingsRow("About & Legal", systemImage: "info.circle", tint: .neutral)
            }
            .accessibilityIdentifier("settings-about")
        } header: {
            Text("About")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Version \(appVersion) (\(buildNumber))")
                .dsText(.support)
        }
    }
}
