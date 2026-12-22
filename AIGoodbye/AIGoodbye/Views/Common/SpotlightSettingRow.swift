//
//  SpotlightSettingRow.swift
//  AIGoodbye
//
//  The "Show in Spotlight" switch, as one row for a settings list:
//
//      SpotlightSettingRow(settings: appState.settings)
//
//  It says under its title what is handed to the system and what never is,
//  because that is the whole question for an app whose promise is privacy.
//  With the Face ID lock on it is off and cannot be switched on, and says
//  why: the system's search would show to anyone holding the unlocked
//  phone the titles the lock is there to hide (`SystemExposure`).
//

import SwiftUI

struct SpotlightSettingRow: View {
    @ObservedObject var settings: SettingsManager
    @ObservedObject private var lock = AppLock.shared

    var body: some View {
        // The explanation is two sentences: under the row at its full
        // width, not in the column the switch leaves beside it.
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Toggle(isOn: Binding(
                // Shown as off while the lock is on, without changing what
                // the user chose: it is back when the lock is switched off.
                get: { settings.showInSpotlight && !lock.isEnabled },
                set: { settings.showInSpotlight = $0 }
            )) {
                DSSettingsRow("Show in Spotlight", systemImage: "magnifyingglass", tint: .neutral)
            }
            // At the largest text sizes the switch goes under the title.
            .toggleStyle(.dsAdaptive)
            .disabled(lock.isEnabled)
            .accessibilityIdentifier("show-in-spotlight")
            .accessibilityHint(Text(verbatim: explanation))

            Text(verbatim: explanation)
                .dsText(.detail)
                .fixedSize(horizontal: false, vertical: true)
                // Read as the switch's hint already.
                .accessibilityHidden(true)
        }
        .padding(.vertical, DS.Space.xxs)
    }

    /// "Private chat" is the name the chat itself uses (New Private Chat);
    /// this sentence said "incognito chat" for the same thing.
    private var explanation: String {
        lock.isEnabled
            ? L10n.text("Off while the app lock is on: system search would show your titles to anyone holding the unlocked device.")
            : L10n.text("Find chats, projects, recordings and library documents from system search, Siri and Shortcuts. Only their titles and one line of each are given to the system, never a private chat, and nothing leaves this device.")
    }
}
