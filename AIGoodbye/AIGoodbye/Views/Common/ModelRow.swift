//
//  ModelRow.swift
//  AIGoodbye
//
//  One row for a model, everywhere a model is listed: the picker, the
//  Models screen in Settings, Setup's suggestion and its other models.
//
//  Why it exists: the audit (D-19, D-20, D-24) found four model lists with
//  four row designs. The picker's row was seven lines of caption type with
//  four kinds of mark, and at the largest text size its fixed columns broke
//  "Apple Intelligence" into letters. This row shows three things: the
//  name, one honest line about what the model is like, and a line of
//  facts in words. Everything else (the long description, what it is good
//  at and not for, the speed measured on this device) opens under it.
//
//  `ModelRow` takes plain values and closures, so a screen can use it
//  without sharing a view model. `CatalogModelRow` below wires it to the
//  engine for a model of the catalog: download, pause, resume, and what
//  went wrong, the same in every list.
//

import SwiftUI

// MARK: - Speed in words

/// A measured speed as a word. The figure alone ("24 tokens per second")
/// tells most people nothing; whether the answer appears faster than they
/// can read it does.
nonisolated enum ModelSpeedVerdict: Equatable, Sendable {
    case fast, good, slow

    /// People read about four words a second, which is about six tokens.
    /// Slower than that and one waits for every line; three times that
    /// and the answer is simply there.
    static func verdict(tokensPerSecond: Double) -> ModelSpeedVerdict {
        if tokensPerSecond >= 18 { return .fast }
        if tokensPerSecond < 6 { return .slow }
        return .good
    }

    var text: String {
        switch self {
        case .fast: return L10n.text("Fast on this device")
        case .good: return L10n.text("Good speed on this device")
        case .slow: return L10n.text("Slow on this device")
        }
    }

    /// Told apart by shape: the three are drawn in the same colour.
    var symbol: String {
        switch self {
        case .fast: return "hare"
        case .good: return "speedometer"
        case .slow: return "tortoise"
        }
    }
}

// MARK: - What a download looks like right now

/// The facts that decide what a downloadable model's row shows, as plain
/// values, so the decision (`ModelRow.Status.resolve`) can be tested
/// without an engine.
nonisolated struct ModelDownloadSnapshot: Equatable, Sendable {
    /// Whether this device can ever run the model.
    var fits = true
    /// Why not, when it cannot.
    var tooLargeReason = ""
    var isDownloaded = false
    /// The engine is loading or fetching this very model.
    var isLoadingThisModel = false
    /// Bytes are (meant to be) arriving, as opposed to the load after them.
    var isTransferring = false
    var isPreparing = false
    var progress: Double = 0
    /// "213 MB of 1.8 GB", while it downloads.
    var figures: String?
    /// "Waiting for Wi-Fi...", "Download stalled...".
    var note: String?
    /// What is on disk when nothing is being fetched: the rest of a
    /// download that was paused or interrupted.
    var bytesOnDisk: Int64 = 0
    var sizeBytes: Int64 = 0
    /// "213 MB of 1.8 GB", for what is on disk.
    var partialFigures: String?
}

// MARK: - The row

/// A model as a row. Collapsed: name (with "Recommended" when it is), one
/// honest line, a line of facts, and what state it is in. Tapping the row
/// chooses the model when `actions.select` is given, otherwise it opens
/// the details; with `select`, a small chevron opens them.
/// At accessibility text sizes everything stacks on full-width lines.
///
/// Usage, with plain values:
///
///     ModelRow(name: "Qwen3.5 Vision 2B",
///              guide: "A good everyday helper. Can invent facts about people and places.",
///              facts: ["1.8 GB", "Sees pictures"],
///              status: .notInstalled, isRecommended: true,
///              actions: .init(select: { choose() }, download: { fetch() }))
///
/// or from the catalog, wired to the engine: `CatalogModelRow(model:engine:...)`.
struct ModelRow: View {

    /// Where the model is and what can be done with it.
    nonisolated enum Status: Equatable, Sendable {
        /// Part of the system (Apple Intelligence): nothing to download.
        case builtIn
        /// On this device, ready.
        case installed
        /// Can be downloaded.
        case notInstalled
        /// Being downloaded. `progress` 0 to 1; `figures` such as
        /// "213 MB of 1.8 GB"; `note` when it waits for Wi-Fi or stalled.
        case downloading(progress: Double, figures: String? = nil, note: String? = nil)
        /// Downloaded and being loaded.
        case preparing
        /// A download that was stopped; what arrived is kept.
        case paused(progress: Double? = nil, figures: String? = nil)
        /// This device can never run it, and why.
        case tooLarge(reason: String)
        /// On another of the user's devices, answering over the local network.
        case onAnotherDevice(deviceName: String, isConnected: Bool)
        /// Cannot be used right now, and why (Apple Intelligence switched off).
        case unavailable(reason: String)
    }

    /// What the row can do. A closure left nil removes its control.
    struct Actions {
        /// Tapping the row: choose this model.
        var select: (() -> Void)?
        var download: (() -> Void)?
        var pause: (() -> Void)?
        var resume: (() -> Void)?
        /// Stop the download if it runs, and delete what has arrived.
        var remove: (() -> Void)?
        /// The button under an error ("Use ... instead").
        var useAlternative: (() -> Void)?

        init(
            select: (() -> Void)? = nil,
            download: (() -> Void)? = nil,
            pause: (() -> Void)? = nil,
            resume: (() -> Void)? = nil,
            remove: (() -> Void)? = nil,
            useAlternative: (() -> Void)? = nil
        ) {
            self.select = select
            self.download = download
            self.pause = pause
            self.resume = resume
            self.remove = remove
            self.useAlternative = useAlternative
        }
    }

    let name: String
    /// The honest one-liner: the strength first, the catch right after.
    let guide: String
    /// Short facts in words: "1.8 GB", "Sees pictures".
    let facts: [String]
    let status: Status
    var isSelected: Bool
    var isRecommended: Bool
    /// Measured on this device; nil until the model has answered here.
    var speed: ModelSpeed?
    /// A limitation worth knowing before choosing ("Doesn't support Greek").
    var notice: String?
    /// Paragraphs shown when the row is open.
    var details: [String]
    /// What went wrong with the last download, shown in place.
    var errorMessage: String?
    /// The title of the button under the error.
    var alternativeTitle: String?
    /// Another model is moving or an answer is being written: Download
    /// and Resume wait.
    var isBusy: Bool
    /// Keeps the open state outside the row, for a list that recycles
    /// its rows. Without it the row remembers by itself.
    var expansion: Binding<Bool>?
    var actions: Actions

    @State private var ownExpanded = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    @Environment(\.dsAnimate) private var animate

    init(
        name: String,
        guide: String,
        facts: [String],
        status: Status,
        isSelected: Bool = false,
        isRecommended: Bool = false,
        speed: ModelSpeed? = nil,
        notice: String? = nil,
        details: [String] = [],
        errorMessage: String? = nil,
        alternativeTitle: String? = nil,
        isBusy: Bool = false,
        expansion: Binding<Bool>? = nil,
        actions: Actions = Actions()
    ) {
        self.name = name
        self.guide = guide
        self.facts = facts
        self.status = status
        self.isSelected = isSelected
        self.isRecommended = isRecommended
        self.speed = speed
        self.notice = notice
        self.details = details
        self.errorMessage = errorMessage
        self.alternativeTitle = alternativeTitle
        self.isBusy = isBusy
        self.expansion = expansion
        self.actions = actions
    }

    // MARK: Derived

    private var isLarge: Bool { room.isTight }

    private var isExpanded: Bool { expansion?.wrappedValue ?? ownExpanded }

    private var hasDetails: Bool { !details.isEmpty || speed != nil }

    /// A model this device cannot run, or one that is switched off, is
    /// shown but cannot be chosen.
    private var isChoosable: Bool {
        switch status {
        case .tooLarge, .unavailable: return false
        default: return true
        }
    }

    /// Tapping the row chooses the model; the details then need a
    /// control of their own.
    private var rowSelects: Bool { isChoosable && actions.select != nil }

    private var verdict: ModelSpeedVerdict? {
        speed.map { ModelSpeedVerdict.verdict(tokensPerSecond: $0.tokensPerSecond) }
    }

    /// "1.8 GB · Sees pictures · Fast on this device".
    private var factsLine: String {
        (facts + [verdict?.text].compactMap { $0 }).joined(separator: " · ")
    }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            header
            if isLarge { largeTextControls }
            statusBlock
            errorBlock
            if isExpanded, hasDetails {
                detailsBlock
                    .transition(DS.Transition.fade)
            }
        }
        .padding(.vertical, DS.Space.xs)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: DS.Space.xs) {
            Button(action: rowTapped) {
                HStack(alignment: .top, spacing: DS.Space.s) {
                    texts
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !isLarge {
                        if isSelected {
                            DSSelectionMark(isOn: true)
                                .padding(.top, DS.Space.xxs)
                        }
                        if !rowSelects, hasDetails {
                            chevron
                                .padding(.top, DS.Space.xs)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ModelRowPressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenLabel))
            .accessibilityValue(Text(rowSelects || !hasDetails ? "" : expansionWord))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)

            if rowSelects, hasDetails, !isLarge {
                Button(action: toggleDetails) {
                    chevron.dsTouchTarget()
                }
                .buttonStyle(ModelRowPressStyle())
                .accessibilityLabel(Text(L10n.text("Details") + ", " + name))
                .accessibilityValue(Text(expansionWord))
                .accessibilityIdentifier("model-details")
            }
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            nameLine
            Text(guide)
                .dsText(.detail)
                .fixedSize(horizontal: false, vertical: true)
            if !factsLine.isEmpty {
                Text(factsLine)
                    .dsText(.meta)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice {
                noteLine(notice, symbol: "exclamationmark.triangle.fill", tint: DS.Palette.warning)
            }
            fixedStateLine
        }
    }

    /// Name and "Recommended" on one line when they fit; otherwise the
    /// chip goes underneath rather than squeezing a name like
    /// "Qwen3.5 Vision 2B" onto two lines beside it.
    @ViewBuilder
    private var nameLine: some View {
        if isRecommended, isLarge {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                nameText
                recommendedChip
            }
        } else if isRecommended {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.s) {
                    nameText
                    recommendedChip
                }
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    nameText
                    recommendedChip
                }
            }
        } else {
            nameText
        }
    }

    private var nameText: some View {
        Text(name)
            .font(DS.TextRole.bodyStrong.font)
            .foregroundStyle(isChoosable ? DS.Palette.textPrimary : DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var recommendedChip: some View {
        DSChip(title: Text(L10n.text("Recommended")), systemImage: "checkmark.seal", tint: .success)
    }

    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.footnote.weight(DS.Symbol.accessory))
            .foregroundStyle(DS.Palette.textSecondary)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .accessibilityHidden(true)
    }

    /// At accessibility text sizes the marks at the trailing edge become
    /// words on a line of their own, so the name keeps the full width.
    @ViewBuilder
    private var largeTextControls: some View {
        if isSelected || hasDetails {
            DSFlow {
                if isSelected {
                    DSChip(title: Text(L10n.text("In Use")), systemImage: "checkmark", tint: .accent)
                        .accessibilityHidden(true)
                }
                if hasDetails, rowSelects {
                    Button(action: toggleDetails) {
                        HStack(spacing: DS.Space.xs) {
                            Text(L10n.text("Details"))
                                .font(DS.TextRole.detail.font.weight(.semibold))
                                .foregroundStyle(DS.Palette.accent)
                            chevron
                        }
                        .dsTouchTarget()
                    }
                    .buttonStyle(ModelRowPressStyle())
                    .accessibilityLabel(Text(L10n.text("Details") + ", " + name))
                    .accessibilityValue(Text(expansionWord))
                    .accessibilityIdentifier("model-details")
                }
            }
        }
    }

    // MARK: State

    /// The states that do not change while one looks at them are a line
    /// of the row itself, read out with it.
    @ViewBuilder
    private var fixedStateLine: some View {
        switch status {
        case .tooLarge(let reason):
            noteLine(reason, symbol: "nosign", tint: DS.Palette.textSecondary)
        case .unavailable(let reason):
            noteLine(reason, symbol: "exclamationmark.circle", tint: DS.Palette.textSecondary)
        case .onAnotherDevice(let deviceName, let isConnected):
            // Told apart by shape as well as by colour.
            noteLine(
                Self.remoteText(deviceName: deviceName, isConnected: isConnected),
                symbol: isConnected ? "network" : "network.slash",
                tint: isConnected ? DS.Palette.success : DS.Palette.warning
            )
        default:
            EmptyView()
        }
    }

    /// The states with a control: siblings of the row's button, not
    /// inside it (a button nested in another button's label fires both).
    @ViewBuilder
    private var statusBlock: some View {
        switch status {
        case .notInstalled:
            if let download = actions.download {
                Button(action: download) {
                    Label {
                        Text(L10n.text("Download"))
                    } icon: {
                        Image(systemName: "arrow.down.circle")
                    }
                }
                .buttonStyle(.dsSecondary(.compact))
                // One model moves at a time: starting a load now would
                // cancel whatever is loading, or pull the weights out
                // from under an answer being written.
                .disabled(isBusy)
                // "Download" alone, ten times down the list, tells a
                // VoiceOver user nothing about which model each fetches.
                .accessibilityLabel(Text(downloadLabel))
            }
        case .downloading(let progress, let figures, let note):
            DSProgressRow(
                title: Text(L10n.text("Downloading \(name)")),
                detail: figures.map { Text($0) },
                progress: progress
            ) {
                if let pause = actions.pause {
                    Button(action: pause) {
                        Image(systemName: "pause.fill")
                    }
                    .buttonStyle(.dsIcon(.soft))
                    .accessibilityLabel(Text(L10n.text("Pause") + ", " + name))
                }
            }
            .accessibilityAddTraits(.updatesFrequently)
            if let note {
                noteLine(note, symbol: "exclamationmark.triangle.fill", tint: DS.Palette.warning)
            }
            removeButton(Text("Stop and Remove"))
        case .preparing:
            DSLoadingRow(text: Text(L10n.text("Preparing \(name)...")))
        case .paused(let progress, let figures):
            DSProgressRow(
                title: Text(L10n.text("Paused")),
                detail: figures.map { Text($0) },
                progress: progress ?? 0
            ) {
                if let resume = actions.resume {
                    Button(action: resume) {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.dsIcon(.soft))
                    .disabled(isBusy)
                    .accessibilityLabel(Text(L10n.text("Resume") + ", " + name))
                }
            }
            removeButton(Text("Remove"))
        case .builtIn, .installed, .tooLarge, .onAnotherDevice, .unavailable:
            EmptyView()
        }
    }

    @ViewBuilder
    private func removeButton(_ title: Text) -> some View {
        if let remove = actions.remove {
            Button(action: remove) { title }
                .buttonStyle(.dsQuiet)
                .accessibilityIdentifier("remove-download")
        }
    }

    @ViewBuilder
    private var errorBlock: some View {
        if let errorMessage {
            noteLine(errorMessage, symbol: "exclamationmark.triangle.fill", tint: DS.Palette.warning)
            // The way on from "does not fit": the model the message
            // names, as a button, instead of a hunt through the list.
            if let alternativeTitle, let useAlternative = actions.useAlternative {
                Button(action: useAlternative) {
                    Text(alternativeTitle)
                }
                .buttonStyle(.dsSecondary(.compact))
            }
        }
    }

    private var detailsBlock: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            if let speed, let verdict {
                // Measured here, not promised: shown only once the model
                // has answered on this device.
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Image(systemName: verdict.symbol)
                            .foregroundStyle(DS.Palette.accent)
                        Text(verdict.text)
                            .foregroundStyle(DS.Palette.textPrimary)
                    }
                    .font(DS.TextRole.detail.font.weight(.semibold))
                    Text(ModelSpeedStore.summary(for: speed))
                        .dsText(.meta)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verdict.text + ". " + ModelSpeedStore.spokenSummary(for: speed)))
            }
            ForEach(Array(details.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .dsText(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .dsCard(.inset, padding: DS.Space.m)
    }

    /// A symbol and a sentence: the symbol carries the colour, the words
    /// stay in a text colour that can be read.
    private func noteLine(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(DS.TextRole.support.font)
    }

    // MARK: Actions

    private func rowTapped() {
        if rowSelects, let select = actions.select {
            select()
        } else {
            toggleDetails()
        }
    }

    private func toggleDetails() {
        guard hasDetails else { return }
        animate(.standard) {
            if let expansion {
                expansion.wrappedValue.toggle()
            } else {
                ownExpanded.toggle()
            }
        }
    }

    // MARK: Words for VoiceOver

    private var expansionWord: String {
        isExpanded ? L10n.text("Expanded") : L10n.text("Collapsed")
    }

    private var downloadLabel: String {
        guard let size = facts.first else { return L10n.text("Download") + ", " + name }
        return L10n.text("Download \(name), \(size)")
    }

    static func remoteText(deviceName: String, isConnected: Bool) -> String {
        L10n.text("On \(deviceName)") + " · "
            + (isConnected ? L10n.text("Connected") : L10n.text("Not found on this network right now"))
    }

    /// The whole row in one breath, in reading order: what it is, what it
    /// is like, the facts, and the state last.
    var spokenLabel: String {
        var parts = [name]
        if isRecommended { parts.append(L10n.text("Recommended")) }
        parts.append(guide)
        parts.append(contentsOf: facts)
        if let notice { parts.append(notice) }
        if let speed, let verdict {
            parts.append(verdict.text)
            parts.append(ModelSpeedStore.spokenSummary(for: speed))
        }
        parts.append(contentsOf: Self.spokenStatus(status))
        if isSelected { parts.append(L10n.text("Currently selected")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func spokenStatus(_ status: Status) -> [String] {
        switch status {
        case .builtIn: return []
        case .installed: return [L10n.text("Downloaded")]
        case .notInstalled: return [L10n.text("Not downloaded")]
        case .downloading(let progress, _, let note):
            let percent = min(max(progress, 0), 1).formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))
            return [L10n.text("Downloading..."), percent, note ?? ""]
        case .preparing: return []
        case .paused: return [L10n.text("Paused")]
        case .tooLarge(let reason): return [reason]
        case .onAnotherDevice(let deviceName, let isConnected):
            return [remoteText(deviceName: deviceName, isConnected: isConnected)]
        case .unavailable(let reason): return [reason]
        }
    }
}

/// The row dims under the finger. It sits in a `List` row or a card that
/// has its own background, so there is nothing of its own to darken.
private struct ModelRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Deciding the state

extension ModelRow.Status {

    /// Less than this on disk is a few configuration files, not a
    /// download worth calling paused.
    nonisolated static let partialDownloadFloor: Int64 = 1_000_000

    /// What a downloadable model's row shows. In this order: a model the
    /// device cannot run says so whatever is on disk; then whatever is
    /// happening right now; then what is on disk.
    nonisolated static func resolve(_ snapshot: ModelDownloadSnapshot) -> ModelRow.Status {
        if !snapshot.fits { return .tooLarge(reason: snapshot.tooLargeReason) }
        if snapshot.isLoadingThisModel {
            if snapshot.isPreparing, !snapshot.isTransferring { return .preparing }
            return .downloading(progress: snapshot.progress, figures: snapshot.figures, note: snapshot.note)
        }
        if snapshot.isDownloaded { return .installed }
        if snapshot.bytesOnDisk >= partialDownloadFloor, snapshot.sizeBytes > 0 {
            let fraction = min(Double(snapshot.bytesOnDisk) / Double(snapshot.sizeBytes), 0.99)
            return .paused(progress: fraction, figures: snapshot.partialFigures)
        }
        return .notInstalled
    }
}

// MARK: - From the catalog

extension ModelRow {

    /// The row of a model of the catalog: name, the honest line, the
    /// facts and the details come from the model; the state and what can
    /// be done come from the caller.
    init(
        model: AIModel,
        status: Status,
        isSelected: Bool = false,
        isRecommended: Bool = false,
        speed: ModelSpeed? = nil,
        notice: String? = nil,
        errorMessage: String? = nil,
        alternativeTitle: String? = nil,
        isBusy: Bool = false,
        expansion: Binding<Bool>? = nil,
        actions: Actions = Actions()
    ) {
        self.init(
            name: model.name,
            guide: model.guideLine,
            facts: Self.facts(for: model),
            status: status,
            isSelected: isSelected,
            isRecommended: isRecommended,
            speed: speed,
            notice: notice,
            details: Self.details(for: model),
            errorMessage: errorMessage,
            alternativeTitle: alternativeTitle,
            isBusy: isBusy,
            expansion: expansion,
            actions: actions
        )
    }

    /// The size and what the model can do, in words. The picker used to
    /// show a row of four unlabeled grey glyphs here.
    static func facts(for model: AIModel) -> [String] {
        var facts = [model.size]
        if model.supportsVision { facts.append(L10n.text("Sees pictures")) }
        if model.capabilities.contains(.multilingual) { facts.append(L10n.text("Many languages")) }
        return facts
    }

    /// What opens under the row: the catalog's own description (the only
    /// place "Pro" is explained), then, in plain words, what this size of
    /// model is good at and what it is not for, then the memory it takes.
    static func details(for model: AIModel) -> [String] {
        [model.fullDescription, model.guideGoodAt, model.guideNotFor, model.memoryRequired]
            .filter { !$0.isEmpty }
    }

    /// Why this device cannot run `model`: which device it is, what the
    /// model needs, and what a model gets here.
    static func tooLargeReason(for model: AIModel) -> String {
        var parts = [DeviceCapability.tooLargeText, model.memoryRequired]
        if model.isMacClass, DeviceCapability.physicalMemoryGB < model.minRecommendedRAMGB {
            parts.append(L10n.text("Needs \(model.minRecommendedRAMGB) GB of memory or more"))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - A catalog model, wired to the engine

/// `ModelRow` for a model of the catalog, with the engine behind it: the
/// state is read from the engine and the disk, Download fetches the model
/// ahead of time without choosing it (the vision model before a trip, the
/// Pro model on home Wi-Fi), Pause keeps what has arrived, and a failure
/// is shown in place with the way on. The same in every list.
///
/// Usage: `CatalogModelRow(model: model, engine: appState.engine,
///     isSelected: isCurrent, onSelect: { choose(model) })`.
/// Leave `onSelect` nil where a model is not chosen by tapping it (the
/// storage list): the row then opens its details.
struct CatalogModelRow: View {
    let model: AIModel
    @ObservedObject var engine: ChatEngine
    var isSelected = false
    /// A limitation worth knowing before choosing.
    var notice: String?
    var onSelect: (() -> Void)?

    /// Each model's measured speed on this device.
    @ObservedObject private var speeds = ModelSpeedStore.shared
    /// What is on disk; a finished or deleted download redraws the row.
    @ObservedObject private var modelManager = ModelManager.shared
    @State private var errorMessage: String?
    /// The next smaller model that fits, when the failure was memory.
    @State private var smallerAlternative: AIModel?
    @State private var confirmsRemoval = false

    private var mlx: MLXService { engine.mlx }

    var body: some View {
        ModelRow(
            model: model,
            status: status,
            isSelected: isSelected,
            isRecommended: model.id == AIModel.shownRecommendationId,
            speed: speeds.speed(for: model.id),
            notice: notice,
            errorMessage: errorMessage,
            alternativeTitle: smallerAlternative.map { L10n.text("Use \($0.name) instead") },
            // While the chat waits for a model that is not here, another
            // one can be downloaded instead: it replaces that download.
            isBusy: mlx.isBusy && !engine.selectedModelIsMissing,
            actions: ModelRow.Actions(
                select: onSelect,
                download: { startDownload() },
                pause: { pauseDownload() },
                resume: { startDownload() },
                remove: model.backend == .mlx ? { confirmsRemoval = true } : nil,
                useAlternative: { useSmallerAlternative() }
            )
        )
        .alert(Text(verbatim: L10n.text("Delete \(model.name)?")), isPresented: $confirmsRemoval) {
            Button("Delete", role: .destructive) {
                Task { await engine.removeDownload(of: model) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: L10n.text("This frees \(AIModel.formattedBytes(modelManager.downloadedSizeBytes(for: model))) right away. You can download \(model.name) again anytime."))
        }
    }

    private var status: ModelRow.Status {
        guard model.backend == .mlx else {
            if model.backend == .appleIntelligence, !engine.appleIntelligence.isAvailable {
                if case .unavailable(let reason) = engine.appleIntelligence.availability {
                    return .unavailable(reason: reason)
                }
                return .unavailable(reason: "")
            }
            return .builtIn
        }
        let fits = model.fitsThisDevice()
        let isLoading = mlx.loadingModelId == model.id
        let onDisk = isLoading ? 0 : modelManager.downloadedSizeBytes(for: model)
        return .resolve(ModelDownloadSnapshot(
            fits: fits,
            tooLargeReason: fits ? "" : ModelRow.tooLargeReason(for: model),
            isDownloaded: model.isDownloaded,
            isLoadingThisModel: isLoading,
            isTransferring: mlx.isDownloading,
            isPreparing: mlx.isPreparingModel,
            progress: mlx.downloadProgress,
            figures: isLoading ? downloadFigures : nil,
            note: isLoading ? downloadNote : nil,
            bytesOnDisk: onDisk,
            sizeBytes: model.sizeBytes,
            partialFigures: Self.figures(done: onDisk, total: model.sizeBytes)
        ))
    }

    private var downloadFigures: String? {
        guard mlx.totalDownloadBytes > 1, mlx.downloadedBytes > 0 else { return nil }
        return Self.figures(done: mlx.downloadedBytes, total: mlx.totalDownloadBytes)
    }

    private static func figures(done: Int64, total: Int64) -> String {
        L10n.text("\(AIModel.formattedBytes(done)) of \(AIModel.formattedBytes(total))")
    }

    private var downloadNote: String? {
        if mlx.isWaitingForWiFi {
            return L10n.text("Waiting for Wi-Fi. Connect to Wi-Fi, or turn off \"Download over Wi-Fi only\" in Settings.")
        }
        if mlx.isDownloadStalled {
            return L10n.text("Download stalled. Check your internet connection.")
        }
        return nil
    }

    private func startDownload() {
        errorMessage = nil
        smallerAlternative = nil
        let engine = self.engine
        let model = self.model
        // The chat has no model yet: the one being fetched now is the one
        // it will use. It used to stay on the other, and go on fetching it.
        let replaces = engine.selectedModelIsMissing && engine.selectedModel.id != model.id
        if replaces { engine.select(model) }
        engine.approveDownload(for: model)
        Task {
            do {
                try await engine.prepare(model)
                // Fetched ahead of time, not chosen: don't keep gigabytes of
                // weights resident for a model nothing is using.
                if !replaces { engine.releaseBorrowedVisionModel(model) }
            } catch is CancellationError {
                // Paused or stopped on purpose; the row says so.
            } catch {
                errorMessage = error.localizedDescription
                smallerAlternative = engine.smallerAlternative(for: error)
            }
        }
    }

    /// Stops the transfer and keeps what has arrived, so Resume continues
    /// from there. The row reads "Paused" from what is on disk, and the
    /// disk is only read again when asked: ask once the transfer has let
    /// go of its files.
    private func pauseDownload() {
        mlx.cancelLoad(of: model.id)
        Task {
            // Harmless `try?`: a cancelled wait only means looking sooner.
            try? await Task.sleep(for: .milliseconds(600))
            modelManager.refreshDiskState()
        }
    }

    private func useSmallerAlternative() {
        guard let smallerAlternative else { return }
        engine.switchToSmallerModel(smallerAlternative)
        errorMessage = nil
        self.smallerAlternative = nil
    }
}

// MARK: - Previews

#Preview("Model rows") {
    List {
        Section {
            ModelRow(
                name: "Apple Intelligence",
                guide: "Instant for everyday text. Cannot see pictures.",
                facts: ["Built in", "Many languages"],
                status: .builtIn,
                isSelected: true,
                speed: ModelSpeed(tokensPerSecond: 51, secondsToFirstWord: 0.6, samples: 4, isEstimate: true, measuredAt: .now),
                details: ["Apple's on-device model, built into iOS.", "Good at: everyday questions.", "Managed by iOS"],
                actions: .init(select: { })
            )
            ModelRow(
                name: "Qwen3.5 Vision 2B",
                guide: "A good everyday helper. Can invent facts about people and places.",
                facts: ["1.8 GB", "Sees pictures", "Many languages"],
                status: .notInstalled,
                isRecommended: true,
                details: ["Qwen3.5 2B (4-bit).", "About 3 GB RAM while active"],
                actions: .init(select: { }, download: { })
            )
            ModelRow(
                name: "Qwen3.5 Vision 4B",
                guide: "Smarter and more careful. Slower, and heavy on memory.",
                facts: ["3.1 GB", "Sees pictures"],
                status: .downloading(progress: 0.42, figures: "1.3 GB of 3.1 GB", note: "Download stalled. Check your internet connection."),
                actions: .init(select: { }, pause: { })
            )
            ModelRow(
                name: "Gemma 4 E2B",
                guide: "A good everyday helper. Can invent facts about people and places.",
                facts: ["2.4 GB", "Sees pictures"],
                status: .paused(progress: 0.2, figures: "480 MB of 2.4 GB"),
                actions: .init(select: { }, resume: { })
            )
            ModelRow(
                name: "Smol Vision",
                guide: "Quick and light. Often wrong on facts and sums.",
                facts: ["1 GB", "Sees pictures"],
                status: .installed,
                speed: ModelSpeed(tokensPerSecond: 4.2, secondsToFirstWord: 3.1, samples: 2, isEstimate: false, measuredAt: .now),
                details: ["SmolVLM2 (4-bit)."]
            )
            ModelRow(
                name: "Qwen3.5 Vision 9B Pro",
                guide: "Thorough with long documents and pictures. Slow to start.",
                facts: ["6 GB", "Sees pictures"],
                status: .tooLarge(reason: "Too large for this iPhone · About 7 GB RAM while active"),
                details: ["Qwen3.5 9B (4-bit)."]
            )
            ModelRow(
                name: "Qwen3.6 27B",
                guide: "The most thorough answers. Takes its time.",
                facts: ["17 GB"],
                status: .onAnotherDevice(deviceName: "Mara's Mac", isConnected: true),
                actions: .init(select: { })
            )
            ModelRow(
                name: "Apple Intelligence",
                guide: "Instant for everyday text. Cannot see pictures.",
                facts: ["Built in"],
                status: .unavailable(reason: "Turn on Apple Intelligence in Settings."),
                errorMessage: nil
            )
        }
    }
}

#Preview("Model rows, largest text, dark") {
    List {
        ModelRow(
            name: "Apple Intelligence",
            guide: "Instant for everyday text. Cannot see pictures.",
            facts: ["Built in", "Many languages"],
            status: .builtIn,
            isSelected: true,
            details: ["Apple's on-device model, built into iOS."],
            actions: .init(select: { })
        )
        ModelRow(
            name: "Qwen3.5 Vision 2B",
            guide: "A good everyday helper. Can invent facts about people and places.",
            facts: ["1.8 GB", "Sees pictures"],
            status: .notInstalled,
            isRecommended: true,
            details: ["Qwen3.5 2B (4-bit)."],
            actions: .init(select: { }, download: { })
        )
    }
    .environment(\.dynamicTypeSize, .accessibility5)
    .preferredColorScheme(.dark)
}
