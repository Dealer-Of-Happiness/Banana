//
//  SiriShortcutsView.swift
//  AIGoodbye
//
//  Settings > Siri & Search: what the app offers to the system. Siri and
//  the Shortcuts app can ask it things; the system's search can find its
//  chats, if the user wants that.
//
//  "Hey Siri, ask AiGoodbye" shipped with no pointer to it anywhere in the
//  app, so a tip and the Shortcuts button were put in Settings, where
//  they were the loudest block of the list (a tip card and a black
//  button between two groups of rows). They have a screen of their own
//  now (docs-internal/DESIGN_AUDIT.md, C-08), shared with the switch that
//  decides what the system's search may show.
//

import SwiftUI
import AppIntents

struct SiriShortcutsView: View {
    @ObservedObject var settings: SettingsManager
    /// The tip can be dismissed with its close button, and stays dismissed.
    @AppStorage("settings_siri_tip_visible") private var showsSiriTip = true
    @DSRoom private var room

    var body: some View {
        Form {
            Section {
                // The tip does not exist on a Mac; the Shortcuts link does.
                #if !targetEnvironment(macCatalyst)
                if showsSiriTip {
                    SiriTipView(intent: AskAiGoodbyeIntent(), isVisible: $showsSiriTip)
                }
                #endif
                ShortcutsLink()
                    // The system's button is one fixed shape. Where room
                    // is tight its label at the user's text size is two
                    // lines, the second outside the shape, white on the
                    // page; there it keeps the default size, at which it
                    // fits.
                    .dynamicTypeSize(...(room.isTight ? DynamicTypeSize.large : DynamicTypeSize.accessibility5))
                    .frame(maxWidth: .infinity)
            } header: {
                Text("Siri & Shortcuts")
                    .foregroundStyle(DS.Palette.textSecondary)
            } footer: {
                Text("Ask a question, summarize or translate a text, start a recording or open a chat by voice or from the Shortcuts app.")
                    .dsText(.support)
            }

            Section {
                SpotlightSettingRow(settings: settings)
            } header: {
                Text("Search")
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .navigationTitle("Siri & Search")
        .dsFittedBarTitle("Siri & Search")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        SiriShortcutsView(settings: SettingsManager())
    }
}
