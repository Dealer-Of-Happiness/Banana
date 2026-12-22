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
    /// How tall what the sheet says is, the buttons under it, and the
    /// strip under those that belongs to the home indicator: together,
    /// the height at which nothing is hidden (`detents`).
    @State private var textHeight: CGFloat = 0
    @State private var buttonsHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// As tall as its content, and no shorter.
    ///
    /// It used to open at half the screen. When the facts became rows
    /// with a symbol each (4.0), half an iPhone showed the first two of
    /// five: that it works offline afterwards, how much space is free and,
    /// when there is not enough, why Download is switched off, all sat
    /// under the buttons with nothing to say so.
    ///
    /// At accessibility sizes, and on a landscape phone, the whole screen:
    /// there the text is taller than any part of it. (On an iPad and a Mac
    /// the sheet is a form in the middle of the window and none of this
    /// applies.)
    private var detents: Set<PresentationDetent> {
        if dynamicTypeSize > .large || verticalSizeClass == .compact { return [.large] }
        // Before the first layout nothing is measured yet.
        guard textHeight > 0, buttonsHeight > 0 else { return [.medium, .large] }
        return [.height(textHeight + buttonsHeight + bottomInset + DS.Space.s), .large]
    }

    private var lacksSpace: Bool {
        guard let freeBytes else { return false }
        return freeBytes < neededBytes
    }

    var body: some View {
        VStack(spacing: 0) {
            // Scrollable content so the buttons below stay reachable at
            // large Dynamic Type sizes.
            ScrollView {
                VStack(spacing: DS.Space.l) {
                    DSSheetHeader(
                        systemImage: "arrow.down.circle",
                        title: Text("Download \(model.name)?"),
                        message: Text(reason)
                    )

                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        fact(Text("One-time download of \(model.size)"), systemImage: "arrow.down.circle")
                        if isOnWiFi {
                            fact(Text("Wi-Fi recommended"), systemImage: "wifi")
                        } else if wifiOnlyDownloads {
                            // The tile carries the colour; the sentence stays
                            // in the text colour, which can be read.
                            fact(
                                Text("You're not on Wi-Fi. This is a large download - it will wait until you are, unless you turn that off in Settings."),
                                systemImage: "wifi.slash", tint: .warning
                            )
                        } else {
                            fact(
                                Text("You're not on Wi-Fi. This large download will use mobile data."),
                                systemImage: "wifi.slash", tint: .warning
                            )
                        }
                        fact(Text("Works fully offline afterward"), systemImage: "airplane")
                        fact(Text("You can delete it anytime in Settings"), systemImage: "trash")
                        if let freeBytes {
                            fact(Text(Self.freeHereText(Self.formatted(freeBytes))), systemImage: "internaldrive")
                            if lacksSpace {
                                fact(
                                    Text(L10n.text("Free up about \(Self.formatted(neededBytes - freeBytes)) first.")),
                                    systemImage: "exclamationmark.triangle.fill", tint: .warning
                                )
                            }
                        }
                    }
                    .dsCard(.grouped)
                }
                .dsScreenMargin()
                .padding(.bottom, DS.Space.l)
                .dsReadableWidth()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height.rounded(.up)
                } action: { height in
                    textHeight = height
                }
            }
            // No rubber-band when everything fits, so a scroll that does
            // happen (accessibility sizes) reads as "there is more".
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: DS.Space.xs) {
                Button {
                    onApprove()
                } label: {
                    Text("Download")
                }
                .buttonStyle(.dsPrimary)
                // Agreeing to a download that the loader then refuses for
                // lack of space only produced a failure banner.
                .disabled(lacksSpace)

                Button(action: onCancel) {
                    Text("Not Now")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.dsQuiet)
            }
            .dsScreenMargin()
            .padding(.bottom, DS.Space.m)
            .dsReadableWidth()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height.rounded(.up)
            } action: { height in
                buttonsHeight = height
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom.rounded(.up)
        } action: { inset in
            bottomInset = inset
        }
        .presentationDetents(detents)
        // The sheet carries a decision and several lines to read. As
        // system glass at the medium detent, the composer's buttons and an
        // attached photo showed through the text.
        .presentationBackground(DS.Palette.backgroundGrouped)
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

    /// One fact about the download: a tile and a sentence, read by
    /// VoiceOver as one element.
    private func fact(_ text: Text, systemImage: String, tint: DSTint = .accent) -> some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            DSIconTile(systemImage, tint: tint)
            text
                .font(DS.TextRole.detail.font)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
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
