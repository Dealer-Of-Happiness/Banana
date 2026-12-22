//
//  PrivacyCenterView.swift
//  AIGoodbye
//
//  Don't just claim privacy - prove it.
//
//  At the top, one sentence worked out from the record the app keeps of
//  its own network requests: what has left this device in the last 30
//  days. Under it the two things that can make something leave it (the
//  online lookup's switch, and the link to the user's own devices), then,
//  each closed until it is opened: the record itself (when, where to,
//  what for, how much), where each kind of data is kept, and two ways to
//  check all of it without trusting the app, Apple's App Privacy Report
//  and Airplane Mode.
//
//  Everything was open at once before: five screens of equal weight, of
//  which the first card was the only part read
//  (docs-internal/DESIGN_AUDIT.md, C-17).
//

import SwiftUI
import Network
import Combine
import UIKit

struct PrivacyCenterView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var audit = NetworkAudit.shared
    @ObservedObject private var link = DeviceLink.shared
    @StateObject private var reachability = Reachability()
    @State private var showAllEvents = false
    /// The three parts under the headline are closed until asked for: the
    /// screen used to be five screens long, all of the same weight, and
    /// the sentence at its top was the only part anyone read.
    @State private var showsRequests = false
    @State private var showsDataMap = false
    @State private var showsCheck = false
    /// Online lookup and iCloud sync as they are set; the screen redraws
    /// when one changes.
    @ScreenTruth.Watching private var truth
    @Environment(\.dsAnimate) private var animate

    var body: some View {
        List {
            headline

            OptionalConnectionsSection(settings: appState.settings)

            Section {
                networkLog
                dataMap
                checkIndependently
            }

            permissions
        }
        .navigationTitle("Privacy Center")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Headline

    private var summary: PrivacyVerdict.Summary {
        PrivacyVerdict.summary(events: audit.events, recordStart: audit.recordStart, now: Date())
    }

    private var headline: some View {
        let text = PrivacyHeadline.text(for: summary)
        return Section {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                SettingsTileHeader {
                    DSIconTile(text.symbol, tint: text.isAlert ? .warning : .success, size: DS.Size.featureTile)
                } text: {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(verbatim: text.title)
                            .dsText(.sectionTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: text.detail)
                            .dsText(.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // What the app is built to do, whatever the record says.
                // Names the online lookup, so the sentence stays true for
                // someone who has switched it on, iCloud sync when that
                // is on, and the link to the user's own devices when that
                // is: with it, "on this device" alone would be untrue
                // (`ScreenTruth.connections`).
                Text(verbatim: ScreenTruth.connections(truth, deviceLink: link.isSharing || link.usesOtherDevices))
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, DS.Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Network record

    private var requestCount: String {
        audit.totalCount.formatted(.number.locale(L10n.locale))
    }

    private var networkLog: some View {
        DisclosureGroup(isExpanded: $showsRequests) {
            if audit.events.isEmpty {
                // Green on the icon only: green text on white is ~2:1.
                // "On record", not "in the last 90 days": a record that
                // began this morning cannot speak for three months.
                DSSettingsRow("No network requests on record", systemImage: "checkmark.circle", tint: .success)
            } else {
                ForEach(showAllEvents ? audit.events : Array(audit.events.prefix(5))) { event in
                    eventRow(event)
                }

                if audit.events.count > 5 {
                    Button(showAllEvents ? L10n.text("Show Less") : L10n.text("Show All")) {
                        animate(.standard) { showAllEvents.toggle() }
                    }
                }
            }

            Text(verbatim: L10n.text("Recorded on this device and kept for 90 days. You should only ever see model downloads from Hugging Face, or from ModelScope where Hugging Face can't be reached, and, with online lookup switched on, wikipedia.org and the sites of links you sent. Sizes are approximate.")
                 + " " + L10n.text("Sessions between your own devices on your local network are listed here too, under the other device's name."))
                .dsText(.support)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            // Every request since the app was installed; the list under
            // it holds the last 90 days of them.
            DSSettingsRow(
                "Network Requests",
                systemImage: "arrow.up.arrow.down",
                tint: .neutral,
                value: Text(verbatim: requestCount).monospacedDigit()
            )
        }
    }

    private func eventRow(_ event: NetworkEvent) -> some View {
        let when = event.date.aigFormatted(date: .abbreviated, time: .shortened)
        let sizes = PrivacyHeadline.sizeText(for: event)
        return VStack(alignment: .leading, spacing: DS.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                // The kinds are told apart by shape as well as by color.
                Image(systemName: PrivacyHeadline.symbol(for: event.kind))
                    .fontWeight(DS.Symbol.row)
                    .foregroundStyle(event.kind == .other ? DS.Palette.warning : DS.Palette.accent)
                    .accessibilityHidden(true)
                Text(verbatim: event.host)
                    .dsText(.body)
            }
            Text(verbatim: sizes.map { event.purpose + " · " + $0.shown } ?? event.purpose)
                .dsText(.detail)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: when)
                .dsText(.meta)
        }
        .padding(.vertical, DS.Space.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([event.host, event.purpose, when, sizes?.spoken].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: - Where data lives

    private var dataMap: some View {
        DisclosureGroup(isExpanded: $showsDataMap) {
            // With iCloud sync on, these three say that a copy is in the
            // user's iCloud, encrypted: "never uploaded" was written
            // before there was sync.
            dataRow("Your messages", ScreenTruth.stored(truth), "bubble.left.and.text.bubble.right")
            dataRow("Photos and documents you attach", ScreenTruth.attachments(truth), "doc.on.doc")
            dataRow("Voice", L10n.text("Recognized on this device by Apple's offline engine"), "waveform")
            dataRow("Memory and library", ScreenTruth.stored(truth), "brain.head.profile")
            // The most sensitive data the app holds, and the one place the
            // backup story differs: someone restoring a phone should know
            // beforehand that recordings do not come back.
            dataRow("Recordings", L10n.text("Audio and transcripts stay on this device and are left out of iCloud backup"), "waveform.badge.mic")
            // The system fetches these itself, so they never appear in the
            // network log above; saying so keeps that log honest. ("By
            // iOS" was said on the Mac too.)
            dataRow("Speech language packs", DeviceCapability.isMac
                    ? L10n.text("Downloaded by macOS from Apple the first time you speak or record in a language")
                    : L10n.text("Downloaded by iOS from Apple the first time you speak or record in a language"), "arrow.down.circle")
            dataRow(
                title: Text(verbatim: OnlineLookup.Explanation.title),
                truth.onlineLookup
                    ? L10n.text("On: search words go to wikipedia.org, and a link you send is opened at its site")
                    : L10n.text("Off: nothing is looked up online"),
                "globe")
            // The same sentence as the row above the record: with the
            // link on, questions do leave this device for another of the
            // user's own.
            dataRow(title: Text(verbatim: DeviceLink.Explanation.title), DeviceLinkStatus.text(for: link), "laptopcomputer.and.iphone")
            dataRow("Analytics", L10n.text("None collected"), "chart.bar.xaxis")
            dataRow("Advertising", L10n.text("None, ever"), "megaphone")
        } label: {
            DSSettingsRow("Where Your Data Goes", systemImage: "map", tint: .neutral)
        }
    }

    private func dataRow(_ title: LocalizedStringKey, _ value: String, _ symbol: String) -> some View {
        dataRow(title: Text(title), value, symbol)
    }

    private func dataRow(title: Text, _ value: String, _ symbol: String) -> some View {
        DSSettingsRow(title: title, systemImage: symbol, tint: .neutral, detail: Text(verbatim: value))
            .accessibilityElement(children: .combine)
    }

    // MARK: - Checking it without trusting the app

    private var checkIndependently: some View {
        DisclosureGroup(isExpanded: $showsCheck) {
            // Apple's report is a feature of iOS and iPadOS; a Mac has
            // no such list, so there the steps would lead nowhere.
            if !DeviceCapability.isMac {
                DSSettingsRow(
                    "Apple's App Privacy Report",
                    systemImage: "list.bullet.rectangle",
                    tint: .neutral,
                    detail: Text("iOS can keep its own list of every internet address an app contacts. AiGoodbye cannot change that list.")
                )
                .accessibilityElement(children: .combine)

                ForEach(Array(PrivacyHeadline.reportSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                        // Verbatim: a number and a full stop need no translation.
                        Text(verbatim: "\(index + 1).")
                            .font(DS.TextRole.detail.font.weight(.semibold))
                            .foregroundStyle(DS.Palette.textPrimary)
                            .monospacedDigit()
                            .accessibilityHidden(true)
                        Text(verbatim: step)
                            .font(DS.TextRole.detail.font)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Step \(index + 1): \(step)"))
                }
            }

            DSSettingsRow(
                title: Text(verbatim: reachability.isOnline
                            ? L10n.text("This device is online")
                            : L10n.text("This device is offline")),
                systemImage: reachability.isOnline ? "wifi" : (DeviceCapability.isMac ? "wifi.slash" : "airplane"),
                tint: reachability.isOnline ? .accent : .success,
                detail: Text(verbatim: offlineAdvice)
            )
            .accessibilityElement(children: .combine)
        } label: {
            DSSettingsRow("Check It Yourself", systemImage: "checklist", tint: .neutral)
        }
    }

    /// What to try, in the words of the device: a Mac has no Airplane Mode.
    private var offlineAdvice: String {
        guard reachability.isOnline else {
            return L10n.text("Go ahead and chat now - the AI still answers, with no connection at all.")
        }
        return DeviceCapability.isMac
            ? L10n.text("Turn off Wi-Fi, then come back and chat. Everything keeps working.")
            : L10n.text("Turn on Airplane Mode, then come back and chat. Everything keeps working.")
    }

    // MARK: - Permissions

    private var permissions: some View {
        Section {
            Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                DSSettingsRow(
                    title: DeviceCapability.isMac
                        ? Text("Review Permissions in System Settings")
                        : Text("Review Permissions in Settings"),
                    systemImage: "gear",
                    tint: .neutral,
                    value: Text(Image(systemName: "arrow.up.right"))
                )
            }
            .accessibilityLabel(DeviceCapability.isMac
                                ? Text("Review Permissions in System Settings")
                                : Text("Review Permissions in Settings"))
        } header: {
            Text("Permissions")
                .foregroundStyle(DS.Palette.textSecondary)
        } footer: {
            Text("The app asks for the camera, microphone and speech recognition only when you use those features, and works fully without them.")
                .dsText(.support)
        }
    }
}

// MARK: - Optional connections

/// The two things that let something leave this device for anything but
/// a model download, each off until the user turns it on: the online
/// lookup, as a switch that can be seen and reached without opening
/// anything, and the link to the user's own devices, as the way to its
/// screen. A view of its own because it must redraw when the setting
/// changes, and `AppState` does not republish its settings.
private struct OptionalConnectionsSection: View {
    @ObservedObject var settings: SettingsManager
    @ObservedObject private var link = DeviceLink.shared
    @State private var showsWhatIsSent = false

    var body: some View {
        let explanation = OnlineLookup.Explanation.self
        Section {
            // Read with the switch, before it is turned on: what it does,
            // and that it is off until then.
            SettingsSwitchRow(
                title: Text(verbatim: explanation.title),
                systemImage: "globe",
                detail: Text(verbatim: explanation.summary + " " + explanation.offByDefault),
                detailBelow: true,
                isOn: $settings.onlineLookupEnabled
            )

            // The rest of what the switch does, one paragraph, for
            // whoever wants all of it before turning it on. These were
            // five grey paragraphs laid out as five rows.
            DisclosureGroup(isExpanded: $showsWhatIsSent) {
                Text(verbatim: [explanation.whatIsSent, explanation.whoReceivesIt, explanation.direct, explanation.audit]
                    .joined(separator: " "))
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
            } label: {
                Text("What Is Sent")
                    .dsText(.body)
                    .settingsDisclosureWords()
            }

            NavigationLink {
                DevicesView()
            } label: {
                DSSettingsRow(
                    title: Text(verbatim: DeviceLink.Explanation.title),
                    systemImage: "laptopcomputer.and.iphone",
                    tint: .neutral,
                    detail: Text(verbatim: DeviceLinkStatus.text(for: link))
                )
            }
            .accessibilityHint(Text(verbatim: DeviceLink.Explanation.summary))
        } header: {
            Text("Optional")
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}

// MARK: - The words for the record

/// What the Privacy Center says about a `PrivacyVerdict`, apart from the
/// view so the wording can be tested against the record it is made from.
enum PrivacyHeadline {

    struct Words: Equatable {
        var title: String
        var detail: String
        var symbol: String
        /// Something in the record needs the user's attention.
        var isAlert: Bool
    }

    static func text(for summary: PrivacyVerdict.Summary) -> Words {
        // "in the last 30 days", or "since 3 Dec" while the record is
        // younger than that: the sentence never covers days nobody recorded.
        let since = summary.since.map { $0.aigFormatted(date: .abbreviated, time: .omitted) }
        let days = PrivacyVerdict.windowDays.formatted(.number.locale(L10n.locale))
        switch summary.verdict {
        case .nothingLeft:
            return Words(
                title: since.map { L10n.text("Nothing has left this device since \($0)") }
                    ?? L10n.text("Nothing has left this device in the last \(days) days"),
                detail: since != nil
                    ? L10n.text("That is the day this record began. The app has made no network request of any kind since then.")
                    : L10n.text("The app has made no network request of any kind in that time."),
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .onlyModels(let requests):
            let count = requests.formatted(.number.locale(L10n.locale))
            return Words(
                title: since.map { L10n.text("Only AI model downloads since \($0)") }
                    ?? L10n.text("Only AI model downloads in the last \(days) days"),
                detail: L10n.text("\(count) requests fetched or checked AI models. Nothing you typed, said, photographed or recorded has left this device."),
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .lookups(let lookups, let models):
            let count = lookups.formatted(.number.locale(L10n.locale))
            let others = models.formatted(.number.locale(L10n.locale))
            return Words(
                title: since.map { L10n.text("\(count) online lookup requests since \($0)") }
                    ?? L10n.text("\(count) online lookup requests in the last \(days) days"),
                detail: L10n.text("You switched online lookup on. Each request carried the search words or the link shown in the list below, and nothing else of yours. \(others) other requests fetched or checked AI models."),
                symbol: "globe", isAlert: false
            )
        case .ownDevices(let sessions, let models):
            let count = sessions.formatted(.number.locale(L10n.locale))
            let others = models.formatted(.number.locale(L10n.locale))
            return Words(
                title: since.map { L10n.text("Nothing has gone to the internet but AI model downloads since \($0)") }
                    ?? L10n.text("Nothing has gone to the internet but AI model downloads in the last \(days) days"),
                detail: L10n.text("\(count) sessions ran between your own paired devices on your local network: questions and answers, encrypted, from one of your devices to the other. \(others) requests fetched or checked AI models."),
                symbol: "checkmark.shield.fill", isAlert: false
            )
        case .unexplained(let requests):
            let count = requests.formatted(.number.locale(L10n.locale))
            return Words(
                title: L10n.text("\(count) requests need a look"),
                detail: L10n.text("The list below has requests AiGoodbye cannot explain. That should never happen. Please use Send Feedback in Settings so it can be looked into."),
                symbol: "exclamationmark.shield.fill", isAlert: true
            )
        }
    }

    static func symbol(for kind: NetworkEvent.Kind) -> String {
        switch kind {
        case .modelDownload: return "arrow.down.circle"
        case .modelCheck: return "magnifyingglass.circle"
        case .onlineLookup: return "globe"
        case .deviceLink: return "network"
        case .other: return "questionmark.circle"
        }
    }

    /// "sent about 310 bytes, received 1.2 MB", as shown and as spoken;
    /// nil when neither is known.
    static func sizeText(for event: NetworkEvent) -> (shown: String, spoken: String)? {
        let sent = event.bytesSent.map(AIModel.formattedBytes)
        let received = event.bytesReceived.map(AIModel.formattedBytes)
        switch (sent, received) {
        case (let sent?, let received?):
            let text = L10n.text("sent about \(sent), received \(received)")
            return (text, text)
        case (let sent?, nil):
            let text = L10n.text("sent about \(sent)")
            return (text, text)
        case (nil, let received?):
            let text = L10n.text("received \(received)")
            return (text, text)
        case (nil, nil):
            return nil
        }
    }

    /// How to see the same list in iOS itself.
    static var reportSteps: [String] {
        [
            L10n.text("Open the Settings app and go to Privacy & Security."),
            L10n.text("Scroll to the bottom, open App Privacy Report and turn it on."),
            L10n.text("Use AiGoodbye for a day or two, then come back to that report."),
            L10n.text("Under App Network Activity, open AiGoodbye. The addresses listed there should match the list on this screen."),
        ]
    }
}

// MARK: - Reachability

@MainActor
final class Reachability: ObservableObject {
    @Published private(set) var isOnline: Bool

    private let monitor = NWPathMonitor()

    init() {
        // Seed from the current path so an offline device never briefly
        // claims to be online.
        isOnline = monitor.currentPath.status == .satisfied
        monitor.pathUpdateHandler = { [weak self] path in
            let owner = self
            let online = path.status == .satisfied
            Task { @MainActor in
                owner?.isOnline = online
            }
        }
        monitor.start(queue: DispatchQueue(label: "aig.reachability"))
    }

    deinit {
        monitor.cancel()
    }
}
