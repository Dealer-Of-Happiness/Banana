//
//  PrivacyCenterView.swift
//  AIGoodbye
//
//  Don't just claim privacy - prove it.
//
//  At the top, one sentence worked out from the record the app keeps of
//  its own network requests: what has left this device in the last 30
//  days. Under it the record itself (when, where to, what for, how much),
//  the one switch that lets the app connect for something other than a
//  model download, and two ways to check all of it without trusting the
//  app: Apple's App Privacy Report, and Airplane Mode.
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
    /// Icon column widths, scaled with Dynamic Type so icons are not
    /// clipped at accessibility sizes.
    @ScaledMetric(relativeTo: .title3) private var statusIconWidth: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var rowIconWidth: CGFloat = 26

    var body: some View {
        List {
            headline

            OnlineLookupSection(settings: appState.settings)

            DeviceLinkPrivacySection()

            networkLog

            checkIndependently

            dataMap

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
        let summary = self.summary
        let text = PrivacyHeadline.text(for: summary)
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: text.symbol)
                        .font(.title)
                        .foregroundStyle(text.isAlert ? Color.orange : Color.green)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(text.title)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(text.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // What the app is built to do, whatever the record says.
                // Names the online lookup, so the sentence stays true for
                // someone who has switched it on.
                // With the link to the user's own devices switched on,
                // "on this device" and "never sent anywhere" would both
                // be untrue; the sentence says what happens instead.
                Text(link.isSharing || link.usesOtherDevices
                     ? L10n.text("Every answer is produced by a model on this device or, when you choose one, by a model on another device of yours over your local network. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent to anyone else.")
                     : L10n.text("Every answer is produced by a model running on this device. The app connects to the internet only to download a model you asked for, to check one you asked to add, and, if you switch it on below, for an online lookup. Your chats, files and recordings are never sent anywhere."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Network record

    private var networkLog: some View {
        Section {
            HStack {
                Label("Requests since install", systemImage: "arrow.up.arrow.down")
                Spacer()
                Text("\(audit.totalCount)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)

            if audit.events.isEmpty {
                // Green on the icon only: green text on white is ~2:1.
                // "On record", not "in the last 90 days": a record that
                // began this morning cannot speak for three months.
                Label {
                    Text("No network requests on record")
                } icon: {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.green)
                }
            } else {
                ForEach(showAllEvents ? audit.events : Array(audit.events.prefix(5))) { event in
                    eventRow(event)
                }

                if audit.events.count > 5 {
                    Button(showAllEvents ? L10n.text("Show Less") : L10n.text("Show All")) {
                        showAllEvents.toggle()
                    }
                }
            }
        } header: {
            Text("Every request the app made")
        } footer: {
            Text(L10n.text("Recorded on this device and kept for 90 days. You should only ever see model downloads from Hugging Face, or from ModelScope where Hugging Face can't be reached, and, with online lookup switched on, wikipedia.org and the sites of links you sent. Sizes are approximate.")
                 + " " + L10n.text("Sessions between your own devices on your local network are listed here too, under the other device's name."))
        }
    }

    private func eventRow(_ event: NetworkEvent) -> some View {
        let when = event.date.aigFormatted(date: .abbreviated, time: .shortened)
        let sizes = PrivacyHeadline.sizeText(for: event)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // The kinds are told apart by shape as well as by color.
                Image(systemName: PrivacyHeadline.symbol(for: event.kind))
                    .font(.caption)
                    .foregroundStyle(event.kind == .other ? Color.orange : Color.blue)
                    .accessibilityHidden(true)
                Text(event.host)
                    .font(.subheadline)
            }
            Text(event.purpose)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(sizes.map { when + " · " + $0.shown } ?? when)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([event.host, event.purpose, when, sizes?.spoken].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: - Checking it without trusting the app

    private var checkIndependently: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("Apple's App Privacy Report", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.medium))
                Text("iOS can keep its own list of every internet address an app contacts. AiGoodbye cannot change that list.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(PrivacyHeadline.reportSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        // Verbatim: a number and a full stop need no translation.
                        Text(verbatim: "\(index + 1).")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                        Text(step)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Step \(index + 1): \(step)"))
                }
            }
            .padding(.vertical, 2)

            HStack(spacing: 12) {
                Image(systemName: reachability.isOnline ? "wifi" : "airplane")
                    .font(.title3)
                    .foregroundStyle(reachability.isOnline ? .blue : .green)
                    .frame(width: statusIconWidth)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(reachability.isOnline
                         ? L10n.text("This device is online")
                         : L10n.text("This device is offline"))
                        .font(.subheadline.weight(.medium))
                    Text(reachability.isOnline
                         ? L10n.text("Turn on Airplane Mode, then come back and chat. Everything keeps working.")
                         : L10n.text("Go ahead and chat now - the AI still answers, with no connection at all."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        } header: {
            Text("Prove it yourself")
        }
    }

    // MARK: - Where data lives

    private var dataMap: some View {
        Section {
            dataRow("Your messages", L10n.text("Stored on this device (included in your iCloud backup, if you use one)"), "bubble.left.and.text.bubble.right")
            dataRow("Photos and documents you attach", L10n.text("Kept with the chat on this device, never uploaded"), "doc.on.doc")
            dataRow("Voice", L10n.text("Recognized on this device by Apple's offline engine"), "waveform")
            dataRow("Memory and library", L10n.text("Stored on this device (included in your iCloud backup, if you use one)"), "brain.head.profile")
            // The most sensitive data the app holds, and the one place the
            // backup story differs: someone restoring a phone should know
            // beforehand that recordings do not come back.
            dataRow("Recordings", L10n.text("Audio and transcripts stay on this device and are left out of iCloud backup"), "waveform.badge.mic")
            // iOS fetches these itself, so they never appear in the network
            // log above; saying so keeps that log honest.
            dataRow("Speech language packs", L10n.text("Downloaded by iOS from Apple the first time you speak or record in a language"), "arrow.down.circle")
            OnlineLookupDataRow(settings: appState.settings, iconWidth: rowIconWidth)
            dataRow("Analytics", L10n.text("None collected"), "chart.bar.xaxis")
            dataRow("Advertising", L10n.text("None, ever"), "megaphone")
        } header: {
            Text("Where your data goes")
        }
    }

    private func dataRow(_ title: LocalizedStringKey, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.blue)
                .frame(width: rowIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                Text(value)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var permissions: some View {
        Section {
            Text("The app asks for the camera, microphone and speech recognition only when you use those features, and works fully without them.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                Label("Review permissions in Settings", systemImage: "gear")
            }
        } header: {
            Text("Permissions")
        }
    }
}

// MARK: - Online lookup

/// The one switch that lets the app connect for something other than a
/// model download, with everything it does said next to it. Views of their
/// own because they must redraw when the setting changes, and `AppState`
/// does not republish its settings.
private struct OnlineLookupSection: View {
    @ObservedObject var settings: SettingsManager

    var body: some View {
        let explanation = OnlineLookup.Explanation.self
        Section {
            Toggle(isOn: $settings.onlineLookupEnabled) {
                Label(explanation.title, systemImage: "globe")
            }
            // Read with the switch, before it is turned on: what it does,
            // and that it is off until then.
            .accessibilityHint(Text(explanation.summary + " " + explanation.offByDefault))

            ForEach(explanation.paragraphs, id: \.self) { paragraph in
                Text(paragraph)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Optional: connect for a lookup")
        }
    }
}

private struct OnlineLookupDataRow: View {
    @ObservedObject var settings: SettingsManager
    let iconWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe")
                .foregroundStyle(.blue)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(OnlineLookup.Explanation.title)
                    .font(.subheadline)
                Text(settings.onlineLookupEnabled
                     ? L10n.text("On: search words go to wikipedia.org, and a link you send is opened at its site")
                     : L10n.text("Off: nothing is looked up online"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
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
