//
//  ModelDownloadConsentSheet.swift
//  AIGoodbye
//
//  Asks before a model is downloaded. Moved out of ChatView.swift
//  unchanged; the voice screen presents it too.
//

import SwiftUI
import UIKit
import Network

// MARK: - Download Consent Sheet

struct ModelDownloadConsentSheet: View {
    /// "12 GB free on this iPhone", naming the device it runs on.
    static func freeHereText(_ amount: String) -> String {
        switch DeviceCapability.kind {
        case .iPhone: L10n.text("\(amount) free on this iPhone")
        case .iPad: L10n.text("\(amount) free on this iPad")
        case .mac: L10n.text("\(amount) free on this Mac")
        }
    }

    let model: AIModel
    let reason: String
    let onApprove: () -> Void
    let onCancel: () -> Void

    /// Live, like Setup's: "Wi-Fi recommended" told a cellular user nothing,
    /// and they learned the download was parked only after agreeing to it.
    @State private var isOnWiFi = true
    @State private var monitor: NWPathMonitor?
    /// Free space for important use, read when the sheet opens.
    @State private var freeBytes: Int64?
    /// What the download still needs, with the same headroom as the
    /// loader's own preflight - which otherwise refuses only after consent.
    @State private var neededBytes: Int64 = 0
    /// Same key as `SettingsManager.wifiOnlyDownloads`.
    @AppStorage("wifi_only_downloads") private var wifiOnlyDownloads = true

    private var lacksSpace: Bool {
        guard let freeBytes else { return false }
        return freeBytes < neededBytes
    }

    var body: some View {
        VStack(spacing: 0) {
            // Scrollable content so the buttons below stay reachable at
            // large Dynamic Type sizes.
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)

                    Text("Download \(model.name)?")
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)

                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 8) {
                        Label {
                            Text("One-time download of \(model.size)")
                        } icon: {
                            Image(systemName: "arrow.down.circle")
                        }
                        if isOnWiFi {
                            Label {
                                Text("Wi-Fi recommended")
                            } icon: {
                                Image(systemName: "wifi")
                            }
                        } else {
                            // Colour on the icon only: orange caption text
                            // fails contrast in light mode.
                            Label {
                                if wifiOnlyDownloads {
                                    Text("You're not on Wi-Fi. This is a large download - it will wait until you are, unless you turn that off in Settings.")
                                } else {
                                    Text("You're not on Wi-Fi. This large download will use mobile data.")
                                }
                            } icon: {
                                Image(systemName: "wifi.slash")
                                    .foregroundStyle(.orange)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        Label {
                            Text("Works fully offline afterward")
                        } icon: {
                            Image(systemName: "airplane")
                        }
                        Label {
                            Text("You can delete it anytime in Settings")
                        } icon: {
                            Image(systemName: "trash")
                        }
                        if let freeBytes {
                            Label {
                                Text(Self.freeHereText(Self.formatted(freeBytes)))
                            } icon: {
                                Image(systemName: "internaldrive")
                            }
                            if lacksSpace {
                                Label {
                                    Text(L10n.text("Free up about \(Self.formatted(neededBytes - freeBytes)) first."))
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.subheadline)
                    .padding(.horizontal)
                }
                .padding(.top, 24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            // No rubber-band when everything fits, so a scroll that does
            // happen (accessibility sizes) reads as "there is more".
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: 10) {
                Button {
                    onApprove()
                } label: {
                    Text("Download")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                // Agreeing to a download that the loader then refuses for
                // lack of space only produced a failure banner.
                .disabled(lacksSpace)

                Button(action: onCancel) {
                    // The frame lives inside the label: applied to the
                    // button it only moves layout, not the tappable area.
                    Text("Not Now")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 16)
            .frame(maxWidth: 500)
        }
        // The system's grabber, not a drawn one: this sheet is a bottom
        // sheet on a phone, but a centered form on a wide window and a
        // full-height one in landscape, where a painted capsule would lie.
        .presentationDragIndicator(.visible)
        .onAppear {
            measureSpace()
            startWatchingNetwork()
        }
        .onDisappear {
            monitor?.cancel()
            monitor = nil
        }
    }

    private static func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(bytes, 0), countStyle: .file)
    }

    private func measureSpace() {
        // A resumed download needs only what is still missing.
        let have = model.backend == .mlx ? ModelManager.shared.downloadedSizeBytes(for: model) : 0
        neededBytes = max(model.sizeBytes - have, 0) + 300_000_000
        freeBytes = try? URL.documentsDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    /// Same pattern as SetupView's.
    private func startWatchingNetwork() {
        // onAppear can fire more than once; a second monitor would leak the
        // first along with its queue and callback.
        monitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                isOnWiFi = !path.isExpensive && path.status == .satisfied
            }
        }
        monitor.start(queue: DispatchQueue(label: "aig.consent.network"))
        self.monitor = monitor
        // Seed from the current path, with the same test as the handler, so
        // "no network at all" doesn't render as "on Wi-Fi".
        let path = monitor.currentPath
        isOnWiFi = !path.isExpensive && path.status == .satisfied
    }
}
