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
        Toggle(isOn: Binding(
            // Shown as off while the lock is on, without changing what
            // the user chose: it is back when the lock is switched off.
            get: { settings.showInSpotlight && !lock.isEnabled },
            set: { settings.showInSpotlight = $0 }
        )) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Show in Spotlight")
                    Text(explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "magnifyingglass")
            }
        }
        .disabled(lock.isEnabled)
        .accessibilityIdentifier("show-in-spotlight")
    }

    private var explanation: String {
        lock.isEnabled
            ? L10n.text("Off while the app lock is on: system search would show your titles to anyone holding the unlocked device.")
            : L10n.text("Find chats, projects, recordings and library documents from system search, Siri and Shortcuts. Only their titles and one line of each are given to the system, never an incognito chat, and nothing leaves this device.")
    }
}
