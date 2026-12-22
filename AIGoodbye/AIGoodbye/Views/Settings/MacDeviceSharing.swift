//
//  MacDeviceSharing.swift
//  AIGoodbye
//
//  The Mac's side of the link between a user's own devices.
//
//  The link is symmetric, and Settings > Devices shows it that way: two
//  switches, either device can answer for the other. In practice it has a
//  direction. The Mac is the device with the memory for a large model, and
//  the iPhone is the one that wants its answers. Someone who opens Devices
//  on the Mac for the first time is there to share, so the screen leads
//  with that: one card that says what sharing gives them and the three
//  steps, and one button that switches sharing on and shows the pairing
//  code. Once sharing is on, or a device is paired, the card is gone and
//  the ordinary screen is all there is.
//
//  The card shows on a Mac only; on an iPhone or iPad `MacSharingIntro`
//  is empty.
//

import SwiftUI

/// The first section of Settings > Devices on a Mac that does not share
/// yet and has no paired device.
struct MacSharingIntro: View {
    @ObservedObject private var link = DeviceLink.shared
    @ObservedObject private var server = DeviceLink.shared.server
    @ObservedObject private var store = DeviceLink.shared.store
    /// The button was pressed and the code is to be shown as soon as the
    /// Mac is listening (starting to listen takes a moment).
    @State private var wantsPairing = false

    /// Whether the card belongs on screen: a Mac, not sharing, never
    /// paired. Plain logic, for the unit tests.
    nonisolated static func isShown(isMac: Bool, isSharing: Bool, hasPairedDevices: Bool) -> Bool {
        isMac && !isSharing && !hasPairedDevices
    }

    var body: some View {
        // The watcher outlives the card: the card goes the moment sharing
        // is on, and the code is asked for a moment after that.
        Group {
            if Self.isShown(isMac: DeviceCapability.isMac, isSharing: link.isSharing, hasPairedDevices: !store.peers.isEmpty) {
                card
            }
        }
        .onChange(of: server.state) { _, state in
            guard wantsPairing, state == .on else { return }
            wantsPairing = false
            if server.pairingCode == nil { server.beginPairing() }
        }
    }

    private var card: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Label {
                    Text("Share this Mac's models with your iPhone")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "macbook.and.iphone")
                        .foregroundStyle(DS.Palette.accent)
                        .accessibilityHidden(true)
                }

                Text("This Mac can run larger models than an iPhone or iPad. Share them, and your other devices ask this Mac over your own network. The answer is written here and shown there.")
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: DS.Space.s) {
                    step(1, Text("Choose Share This Mac's Models below."))
                    step(2, Text("On your iPhone or iPad, open AiGoodbye, then Settings > Devices, and switch on Use models from my other devices."))
                    step(3, Text("Pick this Mac there and type the code shown here."))
                }

                Button {
                    wantsPairing = true
                    link.isSharing = true
                    // Already listening (sharing was only just switched
                    // off and on again): no state change will come.
                    if server.state == .on, server.pairingCode == nil {
                        wantsPairing = false
                        server.beginPairing()
                    }
                } label: {
                    Text("Share This Mac's Models")
                }
                .buttonStyle(.dsPrimary)
                .accessibilityIdentifier("mac-share-models")
            }
            .padding(.vertical, DS.Space.xs)
        } footer: {
            Text("Sharing goes on while AiGoodbye is open, also with its window closed. A Mac that is asleep does not answer.")
        }
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        Label {
            text
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "\(number).circle.fill")
                .foregroundStyle(DS.Palette.accent)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

#if targetEnvironment(macCatalyst)

/// Settings > Devices as a sheet of its own, for the Models menu's
/// "Share with My Devices".
struct MacDevicesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DevicesView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .macControlStyles()
    }
}

#endif
