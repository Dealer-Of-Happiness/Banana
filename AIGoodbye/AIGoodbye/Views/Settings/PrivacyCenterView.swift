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
        .dsFittedBarTitle("Privacy Center")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Headline

    private var summary: PrivacyVerdict.Summary {
        PrivacyVerdict.summary(events: audit.events, recordStart: audit.recordStart, now: Date())
    }

    private var headline: some View {
        // iCloud sync is not in the record (the system carries the copy),
        // so the sentence is told whether it was on in those days.
        let text = PrivacyHeadline.text(
            for: summary, synced: AppTruth.syncedRecently(days: PrivacyVerdict.windowDays))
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
                Text(verbatim: ScreenTruth.connections(ScreenTruth.settings(truth, link: link)))
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, DS.Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Network record

    private var networkLog: some View {
        // What the row's number counts: the entries of the list under
        // it, and nothing else (`NetworkAudit.Tally`).
        let tally = audit.tally()
        return PrivacyDisclosure(isExpanded: $showsRequests) {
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

            // What was counted and is not in the list, said in words:
            // the requests versions before 4.0 counted without keeping
            // them, and entries the list no longer holds.
            ForEach(PrivacyHeadline.unlistedNotes(for: tally), id: \.self) { note in
                Text(verbatim: note)
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } label: {
            // The number of entries in the list under it, with the days
            // the list covers. Until 4.0.1 this was the count since the
            // app was installed: after an update from 3.x it said "22"
            // over a list that had begun that day and was empty.
            DSSettingsRow(
                "Network Requests",
                systemImage: "arrow.up.arrow.down",
                tint: .neutral,
                detail: Text(verbatim: PrivacyHeadline.listScope(for: tally)),
                value: Text(verbatim: tally.listed.formatted(.number.locale(L10n.locale))).monospacedDigit()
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
        PrivacyDisclosure(isExpanded: $showsDataMap) {
            // With iCloud sync on, these three say that a copy is in the
            // user's iCloud, encrypted: "never uploaded" was written
            // before there was sync.
            dataRow("Your messages", ScreenTruth.stored(truth), "bubble.left.and.text.bubble.right")
            dataRow("Photos and documents you attach", ScreenTruth.attachments(ScreenTruth.settings(truth, link: link)), "doc.on.doc")
            dataRow("Voice", L10n.text("Recognized on this device by Apple's offline engine"), "waveform")
            dataRow("Memory and library", ScreenTruth.stored(truth), "brain.head.profile")
            // The most sensitive data the app holds, and the one place the
            // backup story differs: someone restoring a phone should know
            // beforehand that recordings do not come back from the
            // device's own backup, and that a backup made in the app
            // holds them.
            dataRow("Recordings", ScreenTruth.recordings(ScreenTruth.settings(truth, link: link)), "waveform.badge.mic")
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
        PrivacyDisclosure(isExpanded: $showsCheck) {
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

// MARK: - A part that opens

/// The system's disclosure group where there is room. Where room is
/// tight it cut a long title whatever the title asked for
/// ("Netz-", "werkanfr..."), so there the part is an ordinary row that
/// opens it, with its rows under it.
private struct PrivacyDisclosure<Content: View, Label: View>: View {
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content
    @ViewBuilder var label: () -> Label
    @DSRoom private var room
    @Environment(\.dsAnimate) private var animate

    var body: some View {
        if room.isTight {
            Button {
                animate(.standard) { isExpanded.toggle() }
            } label: {
                HStack(spacing: DS.Space.s) {
                    label()
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.Palette.accent)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            if isExpanded { content() }
        } else {
            DisclosureGroup(isExpanded: $isExpanded, content: content, label: label)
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
                detail: Text(verbatim: [explanation.summary, explanation.byItself, explanation.offByDefault].joined(separator: " ")),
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

    // `text(for:synced:)`, the sentence itself, is with the app's other
    // sentences about where data goes: `AppFactsTruthPrivacy.swift`.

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

    /// The days the list of requests covers, for the line under its
    /// row's title: since the day the record began, or the last 90 days
    /// once it is older than what it keeps.
    static func listScope(for tally: NetworkAudit.Tally) -> String {
        guard let since = tally.listedSince else {
            let days = Int(NetworkAudit.keepSeconds / (24 * 60 * 60)).formatted(.number.locale(L10n.locale))
            return L10n.text("In the last \(days) days")
        }
        return L10n.text("Since \(since.aigFormatted(date: .abbreviated, time: .omitted))")
    }

    /// What was counted and is not in the list, each as a sentence; none
    /// when the list holds everything ever counted. The figure stands
    /// after a colon, so the sentence needs no plural.
    static func unlistedNotes(for tally: NetworkAudit.Tally) -> [String] {
        var notes: [String] = []
        let start = tally.recordStart.aigFormatted(date: .abbreviated, time: .omitted)
        if tally.beforeRecord > 0 {
            let count = tally.beforeRecord.formatted(.number.locale(L10n.locale))
            // True after an update from 3.x (counted, never listed) and on
            // a phone set up from a backup (listed on the old phone,
            // whose list is not in the backup).
            notes.append(L10n.text("This list began on \(start). Counted before that day and not in the list: \(count). Versions before 4.0 kept only the number."))
        }
        if tally.noLongerListed > 0 {
            let count = tally.noLongerListed.formatted(.number.locale(L10n.locale))
            let limit = NetworkAudit.maxEvents.formatted(.number.locale(L10n.locale))
            notes.append(L10n.text("Counted since then and no longer in the list, which keeps 90 days and at most \(limit) entries: \(count)."))
        }
        return notes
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
