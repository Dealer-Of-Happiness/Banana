//
//  DevicesView.swift
//  AIGoodbye
//
//  Settings > Devices: the link between a user's own devices.
//
//  Two switches, both off at first. "Share this device's models" is for
//  the device with the large model (a Mac, usually): it shows the name it
//  goes by, what it offers, who is connected, and a way to stop. "Use
//  models from my other devices" is for the other one: it lists what is
//  sharing nearby and pairs with a code.
//
//  Every screen that turns either switch on says, on the same screen,
//  what then travels between the devices (`DeviceLink.Explanation`).
//

import SwiftUI
import UIKit

struct DevicesView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var link = DeviceLink.shared
    /// Observed on their own: the list of connected devices and the
    /// devices nearby change without the switches changing.
    @ObservedObject private var server = DeviceLink.shared.server
    @ObservedObject private var client = DeviceLink.shared.client
    @ObservedObject private var store = DeviceLink.shared.store

    @State private var pairingTarget: DeviceLinkNearbyDevice?
    @State private var typedCode = ""
    @State private var pairingError: String?
    @State private var pairingWith: String?
    @State private var peerToUnpair: DeviceLinkPeer?

    var body: some View {
        List {
            // On a Mac that does not share yet: what sharing is for, and
            // one button for it (empty on iPhone and iPad).
            MacSharingIntro()
            introduction
            sharing
            asking
            if !store.peers.isEmpty { paired }
            whatTravels
        }
        .navigationTitle("Devices")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            L10n.text("Enter the code shown on \(pairingName)"),
            isPresented: Binding(get: { pairingTarget != nil }, set: { if !$0 { pairingTarget = nil } }),
            presenting: pairingTarget
        ) { device in
            TextField(L10n.text("6-digit code"), text: $typedCode)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
            Button(L10n.text("Pair")) { pair(with: device) }
            Button(L10n.text("Cancel"), role: .cancel) { typedCode = "" }
        } message: { _ in
            Text("On the other device, open Settings > Devices and choose Pair a Device.")
        }
        .confirmationDialog(
            L10n.text("Unpair \(unpairingName)?"),
            isPresented: Binding(get: { peerToUnpair != nil }, set: { if !$0 { peerToUnpair = nil } }),
            titleVisibility: .visible,
            presenting: peerToUnpair
        ) { peer in
            Button(L10n.text("Unpair"), role: .destructive) { link.unpair(peer) }
            Button(L10n.text("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("The two devices will not connect again until you pair them once more.")
        }
        .onAppear { client.refresh() }
    }

    private var pairingName: String { pairingTarget?.name ?? "" }
    private var unpairingName: String { peerToUnpair?.name ?? "" }

    // MARK: - Introduction

    private var introduction: some View {
        Section {
            SettingsTileHeader {
                DSIconTile("laptopcomputer.and.iphone", size: DS.Size.featureTile)
            } text: {
                Text(verbatim: DeviceLink.Explanation.summary)
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, DS.Space.xs)
        } footer: {
            Text("Both devices need AiGoodbye and the same Wi-Fi or wired network. Nothing goes to the internet.")
                .dsText(.support)
        }
    }

    // MARK: - Sharing this device's models

    private var sharing: some View {
        Section {
            Toggle(isOn: $link.isSharing) {
                DSSettingsRow("Share this device's models with my other devices", systemImage: "antenna.radiowaves.left.and.right")
            }
            // A title of eight words: at the largest text sizes the
            // switch goes under it.
            .toggleStyle(.dsAdaptive)
            .accessibilityHint(Text(DeviceLink.Explanation.paragraphs.prefix(3).joined(separator: " ")))

            if link.isSharing {
                LabeledContent {
                    TextField(L10n.text("Name"), text: Binding(
                        get: { store.deviceName },
                        set: { store.deviceName = String($0.prefix(DeviceLinkStore.maxNameCharacters)) }
                    ))
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .accessibilityLabel(Text("Name of this device"))
                } label: {
                    Text("Name of this device")
                }

                if server.state == .failed {
                    warning(L10n.text("Sharing could not start. In the Settings app, allow AiGoodbye to use the local network, then switch this on again."))
                } else if server.isHiddenFromOtherDevices {
                    warning(L10n.text("Sharing is on, but your other devices cannot find this one. Allow AiGoodbye to use the local network: on an iPhone or iPad in the Settings app under AiGoodbye, on a Mac in System Settings under Privacy & Security, Local Network."))
                }

                offeredModels
                guests
                pairingControls

                Button(role: .destructive) {
                    link.isSharing = false
                } label: {
                    DSSettingsRow("Stop Sharing", systemImage: "stop.circle", tint: .danger)
                }
            }
        } header: {
            Text("This device answers")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("A paired device gets the model's answer to the prompt it sends, and nothing else: it cannot read this device's chats, memory, documents or files. Your own questions on this device always come first.")
                .dsText(.support)
        }
    }

    @ViewBuilder
    private var offeredModels: some View {
        let models = appState.engine.linkOfferedModels()
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text("Models on offer")
                .dsText(.body)
            if models.isEmpty {
                Text("No model is downloaded on this device yet, so there is nothing to share. Download one in the model picker.")
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(models) { model in
                    Text(verbatim: model.name + " · " + AIModel.formattedBytes(model.sizeBytes))
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, DS.Space.xxs)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var guests: some View {
        if server.guests.isEmpty {
            DSSettingsRow("No device is connected right now", systemImage: "network.slash", tint: .neutral)
        } else {
            ForEach(server.guests) { guest in
                HStack(spacing: DS.Space.s) {
                    DSSettingsRow(
                        title: Text(verbatim: guest.name),
                        systemImage: "network",
                        tint: .success,
                        detail: Text(verbatim: guest.isBeingAnswered ? L10n.text("Being answered now") : L10n.text("Connected"))
                    )
                    if guest.isBeingAnswered {
                        ProgressView()
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if server.isAnswering {
                Button {
                    server.stopAnswering()
                } label: {
                    DSSettingsRow("Stop This Answer", systemImage: "stop.fill")
                }
            }
        }
    }

    @ViewBuilder
    private var pairingControls: some View {
        if let code = server.pairingCode {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Type this code on your other device")
                    .dsText(.detail)
                Text(verbatim: DeviceLinkCrypto.displayed(code))
                    .font(DS.TextRole.display.font.monospaced())
                    .foregroundStyle(DS.Palette.textPrimary)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .textSelection(.enabled)
                    // Read digit by digit, not as "one hundred twenty-three
                    // thousand".
                    .accessibilityLabel(Text(L10n.text("Pairing code") + ": " + code.map(String.init).joined(separator: " ")))
                if let expires = server.pairingExpires {
                    Text(verbatim: L10n.text("The code works once and changes after every attempt. Pairing closes at \(expires.aigFormatted(date: .omitted, time: .shortened))."))
                        .dsText(.support)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, DS.Space.xs)
            Button {
                server.endPairing()
            } label: {
                DSSettingsRow("Close Pairing", systemImage: "xmark")
            }
        } else {
            if server.pairingWasLocked {
                warning(L10n.text("Pairing closed after several wrong codes. Choose Pair a Device to show a new one."))
            }
            Button {
                server.beginPairing()
            } label: {
                DSSettingsRow("Pair a Device", systemImage: "plus")
            }
            .disabled(server.state != .on)
        }
    }

    // MARK: - Using other devices' models

    private var asking: some View {
        Section {
            Toggle(isOn: $link.usesOtherDevices) {
                DSSettingsRow("Use models from my other devices", systemImage: "network")
            }
            .toggleStyle(.dsAdaptive)
            .accessibilityHint(Text(DeviceLink.Explanation.paragraphs.prefix(3).joined(separator: " ")))

            if link.usesOtherDevices {
                if client.isDeniedLocalNetwork {
                    warning(L10n.text("AiGoodbye is not allowed to use the local network, so it cannot find your other devices. In the Settings app, open AiGoodbye and switch Local Network on."))
                }
                ForEach(client.servingPeers) { peer in
                    servingRow(peer)
                }
                nearby
                if let pairingError {
                    warning(pairingError)
                }
            }
        } header: {
            Text("Another device answers")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Models on a paired device appear in the model picker under that device's name. Memory, documents and the answers the app gives itself stay on this device.")
                .dsText(.support)
        }
    }

    private func servingRow(_ peer: DeviceLinkPeer) -> some View {
        let status = Self.statusText(for: peer, reach: client.reach[peer.id])
        let isConnected = client.reach[peer.id] == .connected
        return DSSettingsRow(
            title: Text(verbatim: peer.name),
            systemImage: isConnected ? "network" : "network.slash",
            tint: isConnected ? .success : .neutral,
            detail: Text(verbatim: status)
        )
        .accessibilityElement(children: .combine)
    }

    static func statusText(for peer: DeviceLinkPeer, reach: DeviceLinkClient.Reach?) -> String {
        switch reach {
        case .connected:
            let count = peer.models.count.formatted(.number.locale(L10n.locale))
            return peer.models.count == 1
                ? L10n.text("Connected · 1 model")
                : L10n.text("Connected · \(count) models")
        case .connecting:
            return L10n.text("Connecting...")
        case .away, .none:
            return L10n.text("Not found on this network right now")
        }
    }

    @ViewBuilder
    private var nearby: some View {
        let devices = client.unpairedNearby
        if devices.isEmpty {
            if client.servingPeers.isEmpty {
                HStack(spacing: DS.Space.m) {
                    ProgressView()
                        .accessibilityHidden(true)
                    Text("Looking for a device that is sharing. On the other device, open Settings > Devices and switch sharing on.")
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, DS.Space.xxs)
                .accessibilityElement(children: .combine)
            }
        } else {
            ForEach(devices) { device in
                Button {
                    pairingError = nil
                    typedCode = ""
                    pairingTarget = device
                } label: {
                    HStack(spacing: DS.Space.s) {
                        DSSettingsRow(
                            title: Text(verbatim: device.name),
                            systemImage: "plus",
                            detail: Text("Sharing nearby · Tap to pair")
                        )
                        if pairingWith == device.id {
                            ProgressView()
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .disabled(pairingWith != nil)
                .accessibilityLabel(Text(L10n.text("Pair with \(device.name)")))
            }
        }
    }

    private func pair(with device: DeviceLinkNearbyDevice) {
        let code = typedCode
        typedCode = ""
        pairingError = nil
        pairingWith = device.id
        Task {
            do {
                let peer = try await client.pair(with: device, code: code)
                UIAccessibility.post(notification: .announcement, argument: L10n.text("Paired with \(peer.name)"))
            } catch {
                pairingError = error.localizedDescription
                UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
            }
            pairingWith = nil
        }
    }

    // MARK: - Paired devices

    private var paired: some View {
        Section {
            ForEach(store.peers) { peer in
                // Side by side while both fit; at large text sizes and in
                // long languages the button goes under the device.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DS.Space.s) {
                        pairedLabel(peer)
                        unpairButton(peer)
                    }
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        pairedLabel(peer)
                        unpairButton(peer)
                    }
                }
            }
        } header: {
            Text("Paired devices")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("Each pairing has its own key, kept in this device's Keychain. Unpairing on either device ends it on both the next time they meet.")
                .dsText(.support)
        }
    }

    private func pairedLabel(_ peer: DeviceLinkPeer) -> some View {
        let role = peer.role == .serves
            ? L10n.text("Answers for this device")
            : L10n.text("Is answered by this device")
        let since = L10n.text("Paired \(peer.pairedAt.aigFormatted(date: .abbreviated, time: .omitted))")
        return DSSettingsRow(
            title: Text(verbatim: peer.name),
            systemImage: "link",
            tint: .neutral,
            detail: Text(verbatim: role + "\n" + since)
        )
        .accessibilityElement(children: .combine)
    }

    private func unpairButton(_ peer: DeviceLinkPeer) -> some View {
        Button {
            peerToUnpair = peer
        } label: {
            Text("Unpair")
        }
        // Asks first (the dialog above), so tinted, not solid.
        .buttonStyle(.dsDestructive(solid: false, size: .compact))
        .accessibilityLabel(Text(verbatim: L10n.text("Unpair \(peer.name)")))
    }

    // MARK: - What travels

    private var whatTravels: some View {
        Section {
            ForEach(DeviceLink.Explanation.paragraphs, id: \.self) { paragraph in
                Text(verbatim: paragraph)
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("What travels between your devices")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    private func warning(_ text: String) -> some View {
        DSBanner(.warning, message: Text(verbatim: text))
            .listRowInsets(EdgeInsets(top: DS.Space.s, leading: DS.Space.s, bottom: DS.Space.s, trailing: DS.Space.s))
    }
}

// MARK: - In the Privacy Center

/// The link in one line, for the Privacy Center's row that leads here and
/// for its list of where data goes: whether it is on, and in which
/// direction questions travel.
enum DeviceLinkStatus {
    static func text(for link: DeviceLink) -> String {
        switch (link.isSharing, link.usesOtherDevices) {
        case (false, false): return L10n.text("Off: no questions or answers travel between your devices")
        case (true, false): return L10n.text("On: this device answers for your paired devices")
        case (false, true): return L10n.text("On: a paired device can answer for this one")
        case (true, true): return L10n.text("On: in both directions between your paired devices")
        }
    }
}

#Preview {
    NavigationStack {
        DevicesView()
            .environmentObject(AppState())
    }
}
