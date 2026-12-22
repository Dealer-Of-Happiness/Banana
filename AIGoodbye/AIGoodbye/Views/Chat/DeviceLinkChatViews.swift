//
//  DeviceLinkChatViews.swift
//  AIGoodbye
//
//  What the chat shows of the link to the user's other devices: a small
//  indicator while a model on another device is the one answering, and
//  the offer to carry on with a model on this device when that one could
//  not be reached or stopped answering halfway.
//
//  Both are views of their own that read `DeviceLink` and the engine, so
//  the chat screen places them and knows nothing else about the link.
//

import SwiftUI
import UIKit

/// "On Mac Studio", and "Answering on Mac Studio" while the answer comes
/// in. Draws nothing while a model on this device is selected.
struct DeviceLinkHeaderIndicator: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var client = DeviceLink.shared.client
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let model = appState.engine.selectedModel
        if model.backend == .deviceLink, let device = client.deviceName(for: model) {
            let isAnswering = client.answeringDeviceName != nil
            HStack(spacing: 6) {
                Image(systemName: "network")
                    // A pulse while the answer arrives; still for people
                    // who asked for less motion, where the words change
                    // instead.
                    .symbolEffect(.pulse, isActive: isAnswering && !reduceMotion)
                    .accessibilityHidden(true)
                Text(isAnswering ? L10n.text("Answering on \(device)") : L10n.text("On \(device)"))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color(.systemGray6)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(isAnswering
                ? L10n.text("The answer is coming from \(device), over your local network")
                : L10n.text("Answers come from \(device), over your local network")))
        }
    }
}

/// Shown after an answer from another device did not arrive, or not all
/// of it: what this device can do instead. What arrived is already in the
/// chat; switching models keeps it, and the next message goes to the
/// model on this device with the whole chat in front of it.
struct DeviceLinkInterruptionBanner: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var client = DeviceLink.shared.client
    @State private var showsModelPicker = false

    var body: some View {
        if let interruption = client.interruption {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "network.slash")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.explanation(for: interruption, fallback: appState.engine.localFallbackModel?.name))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)

                    if let fallback = appState.engine.localFallbackModel {
                        Button {
                            appState.engine.continueOnLocalModel()
                            UIAccessibility.post(
                                notification: .announcement, argument: L10n.text("Now using \(fallback.name) on this device"))
                        } label: {
                            Text(L10n.text("Continue with \(fallback.name)"))
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                    } else {
                        Button {
                            showsModelPicker = true
                        } label: {
                            Text("Choose a Model on This Device")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                    }
                }

                Spacer(minLength: 0)

                Button {
                    client.interruption = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("Dismiss"))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemGray6))
            .sheet(isPresented: $showsModelPicker) {
                ModelSelectionView()
                    .environmentObject(appState)
            }
        }
    }

    /// The offer in words: what happened is in the error above it; this
    /// says what can be done about it.
    static func explanation(for interruption: DeviceLinkClient.Interruption, fallback: String?) -> String {
        let device = interruption.deviceName
        let what = interruption.keptPartialAnswer
            ? L10n.text("\(device) stopped answering. The part of the answer that arrived is kept.")
            : L10n.text("\(device) is not answering.")
        guard let fallback else {
            return what + " " + L10n.text("This device has no model of its own yet. Choose one to carry on here.")
        }
        return what + " " + L10n.text("\(fallback) on this device can carry on from here, with the whole chat.")
    }
}
