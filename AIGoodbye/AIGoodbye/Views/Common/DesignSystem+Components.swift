//
//  DesignSystem+Components.swift
//  AIGoodbye
//
//  The views the audit asked for again and again, built once: an icon
//  tile, section header, settings row, list row, chip, badge, wrapping
//  row, selection mark, empty state, banner, sheet header, loading and progress rows,
//  the wordmark, and the close and confirm buttons of a sheet.
//
//  They take `Text` (or a `LocalizedStringKey`), never a pre-formatted
//  `String` they would have to guess the language of, and they own no
//  strings of their own beyond ones the app already has ("Dismiss",
//  "Close"), so adding one of them to a screen adds nothing to translate.
//

import SwiftUI

// MARK: - Tints

/// The colour families a small component can be drawn in. Each has a
/// foreground that reads as text and a soft background to sit on.
nonisolated enum DSTint {
    case accent, neutral, success, warning, danger, project

    var foreground: Color {
        switch self {
        case .accent: return DS.Palette.accent
        case .neutral: return DS.Palette.textSecondary
        case .success: return DS.Palette.success
        case .warning: return DS.Palette.warning
        case .danger: return DS.Palette.danger
        case .project: return DS.Palette.project
        }
    }

    var soft: Color {
        switch self {
        case .accent: return DS.Palette.accentSoft
        case .neutral: return DS.Palette.surfaceInset
        case .success: return DS.Palette.successSoft
        case .warning, .project: return DS.Palette.warningSoft
        case .danger: return DS.Palette.dangerSoft
        }
    }
}

// MARK: - Icon tile

/// A symbol on a rounded, tinted square: the leading icon of a settings
/// row (30 pt) or a feature card (44 pt). Decorative: hidden from VoiceOver.
/// Usage: `DSIconTile("externaldrive", tint: .accent)`,
/// `DSIconTile("waveform", size: DS.Size.featureTile)`.
struct DSIconTile: View {
    let systemName: String
    var tint: DSTint = .accent
    private let baseSize: CGFloat
    /// Set in `init`: the tile grows with the text size, from whichever
    /// base size the caller picked.
    @ScaledMetric private var scaledSize: CGFloat

    init(_ systemName: String, tint: DSTint = .accent, size: CGFloat = DS.Size.iconTile) {
        self.systemName = systemName
        self.tint = tint
        self.baseSize = size
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    /// Grows with the text, but only by a third: at the largest sizes a
    /// tile that kept pace took the width the title needs (a file name
    /// was broken into syllables beside an 84 pt tile). The system's own
    /// Settings icons do not grow at all.
    private var side: CGFloat {
        min(scaledSize, baseSize * 1.34)
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: side * 0.5, weight: DS.Symbol.tile))
            .foregroundStyle(tint.foreground)
            .frame(width: side, height: side)
            .background(tint.soft, in: DS.shape(side * 0.27))
            .accessibilityHidden(true)
    }
}

// MARK: - Section header

/// The header above a group in a custom (non-`Form`) list: "Projects",
/// "Today". Marked as a header for VoiceOver. Inside a `Form` or `List`
/// use the section's own `header:` instead.
/// Usage: `DSSectionHeader("Projects")`, or with a trailing control:
/// `DSSectionHeader("Projects") { Button("New", ...) }`.
struct DSSectionHeader<Trailing: View>: View {
    let title: Text
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: LocalizedStringKey, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = Text(title)
        self.trailing = trailing
    }

    init(title: Text, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            title
                .dsText(.groupHeader)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.l)
        .padding(.bottom, DS.Space.xs)
    }
}

extension DSSectionHeader where Trailing == EmptyView {
    init(_ title: LocalizedStringKey) {
        self.init(title) { EmptyView() }
    }

    init(title: Text) {
        self.init(title: title) { EmptyView() }
    }
}

// MARK: - Settings row

/// The label of a row in Settings and its sub-screens: icon tile, title,
/// an optional second line, an optional value at the trailing edge. Use
/// it as the label of a `NavigationLink`, `Button`, `Toggle` or `Picker`;
/// the row brings no chevron of its own. At accessibility text sizes the
/// value moves under the title instead of squeezing it. With the
/// `.danger` tint the title is red too: a destructive row.
/// Usage: `NavigationLink { MemoryView() } label: {
///     DSSettingsRow("Memory", systemImage: "brain.head.profile", value: Text("12 remembered")) }`.
struct DSSettingsRow: View {
    let title: Text
    let systemImage: String
    var tint: DSTint = .accent
    var detail: Text?
    var value: Text?
    /// Tight: at the accessibility text sizes, and on a narrow screen
    /// with large text, where the value beside the title left it
    /// "Netzwerkanfr..." (an iPhone SE with Display Zoom).
    @DSRoom private var room
    /// From a line's baseline up to its middle, for body text: where the
    /// tile sits beside a tall block of words (`DSTileBeside`).
    @ScaledMetric(relativeTo: .body) private var firstLineMiddle: CGFloat = 6

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        tint: DSTint = .accent,
        detail: Text? = nil,
        value: Text? = nil
    ) {
        self.init(title: Text(title), systemImage: systemImage, tint: tint, detail: detail, value: value)
    }

    init(title: Text, systemImage: String, tint: DSTint = .accent, detail: Text? = nil, value: Text? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.detail = detail
        self.value = value
    }

    var body: some View {
        DSTileBeside(firstLineMiddle: firstLineMiddle, sitsAtFirstLine: room.isTight) {
            DSIconTile(systemImage, tint: tint)
            if room.isTight {
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    texts
                    value?.dsText(.detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: DS.Space.m) {
                    texts
                    Spacer(minLength: DS.Space.s)
                    value?
                        .dsText(.detail)
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
            }
        }
        .padding(.vertical, DS.Space.xxs)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            title
                .font(DS.TextRole.body.font)
                .foregroundStyle(tint == .danger ? DS.Palette.danger : DS.Palette.textPrimary)
                // As many lines as the words need, whatever the
                // container allows its labels: as the label of a
                // `DisclosureGroup` in a list a title got two lines and
                // then "...", and "Netzwerkanfragen" beside its count
                // was "Netz-", "werkanfr...".
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            detail?
                .dsText(.detail)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A tile and the words beside it. The tile is centred on the words, as
/// in the system's Settings. Where room is tight (`sitsAtFirstLine`) and
/// the words are a tall block, it sits at their first line instead:
/// centred on seven lines of large text the tile was far below the title
/// it belongs to, and the row looked centred in a list where everything
/// else is aligned to the leading edge (reported from an iPhone SE with
/// Larger Text). Where there is room nothing moves.
/// Usage: `DSTileBeside(firstLineMiddle: 6, sitsAtFirstLine: room.isTight)
///     { DSIconTile("map"); words }`, with exactly two children.
struct DSTileBeside: Layout {
    var spacing: CGFloat = DS.Space.m
    /// From the first line's baseline up to its middle.
    var firstLineMiddle: CGFloat
    /// The tile goes to the first line of a tall block of words.
    var sitsAtFirstLine = false
    /// The words are "tall" from this many tile heights on: a title and
    /// one more line stay centred on the tile.
    static let tallFrom: CGFloat = 2

    /// Where the tile's top goes, measured from the top of the row.
    /// - Parameters:
    ///   - wordsTop: where the words begin.
    ///   - firstBaseline: their first baseline, from `wordsTop`.
    nonisolated static func tileTop(
        rowHeight: CGFloat, tile: CGFloat, wordsHeight: CGFloat, wordsTop: CGFloat,
        firstBaseline: CGFloat, firstLineMiddle: CGFloat, sitsAtFirstLine: Bool
    ) -> CGFloat {
        let centred = (rowHeight - tile) / 2
        guard sitsAtFirstLine, wordsHeight > tile * tallFrom else { return centred }
        let lineMiddle = wordsTop + firstBaseline - firstLineMiddle
        return min(centred, max(0, lineMiddle - tile / 2))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        guard subviews.count == 2 else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        let tile = subviews[0].sizeThatFits(.unspecified)
        let wordsWidth = proposal.width.map { max(0, $0 - tile.width - spacing) }
        let words = subviews[1].sizeThatFits(ProposedViewSize(width: wordsWidth, height: proposal.height))
        return CGSize(width: tile.width + spacing + words.width, height: max(tile.height, words.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let tile = subviews[0].sizeThatFits(.unspecified)
        let wordsProposal = ProposedViewSize(width: max(0, bounds.width - tile.width - spacing), height: bounds.height)
        let words = subviews[1].dimensions(in: wordsProposal)
        let wordsTop = (bounds.height - words.height) / 2
        let tileTop = Self.tileTop(
            rowHeight: bounds.height, tile: tile.height, wordsHeight: words.height, wordsTop: wordsTop,
            firstBaseline: words[VerticalAlignment.firstTextBaseline], firstLineMiddle: firstLineMiddle,
            sitsAtFirstLine: sitsAtFirstLine)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + tileTop),
            proposal: ProposedViewSize(tile))
        subviews[1].place(
            at: CGPoint(x: bounds.minX + tile.width + spacing, y: bounds.minY + wordsTop),
            proposal: wordsProposal)
    }
}

// MARK: - Switch that makes room

/// A switch whose label gets the full width at accessibility text sizes:
/// the switch moves under it. For every `Toggle` whose label is a
/// `DSSettingsRow` or more than a word or two; beside a switch, a title
/// at the largest size has room for one syllable per line.
/// Usage: `Toggle(isOn: $on) { DSSettingsRow(...) }.toggleStyle(.dsAdaptive)`.
struct DSAdaptiveToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        AdaptiveToggle(configuration: configuration)
    }

    private struct AdaptiveToggle: View {
        let configuration: ToggleStyleConfiguration
        /// Tight also on a narrow screen with large text: beside the
        /// switch an iPhone SE with Display Zoom had 120 pt for the
        /// label.
        @DSRoom private var room

        var body: some View {
            if room.isTight {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    configuration.label
                    // The plain switch, named explicitly: without it this
                    // style would be asked to style its own switch.
                    Toggle(isOn: configuration.$isOn) { EmptyView() }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                // One switch to VoiceOver, with the label as its name.
                .accessibilityRepresentation {
                    Toggle(isOn: configuration.$isOn) { configuration.label }
                        .toggleStyle(.switch)
                }
            } else {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        }
    }
}

extension ToggleStyle where Self == DSAdaptiveToggleStyle {
    static var dsAdaptive: DSAdaptiveToggleStyle { DSAdaptiveToggleStyle() }
}

// MARK: - List row

/// A row of a custom list: the side menu's chats, search results, a
/// project's chats. Title and subtitle on up to two lines each, a small
/// trailing note (a time, a count), and a highlight when selected. Put
/// it in a `Button` with `.buttonStyle(.dsRow)`.
/// Usage: `DSListRow(title: Text(chat.displayTitle), subtitle: Text(chat.previewText),
///     meta: Text(chat.updatedAt.aigRelative()), isSelected: isCurrent)`.
struct DSListRow<Leading: View>: View {
    let title: Text
    var subtitle: Text?
    var meta: Text?
    var isSelected = false
    /// One line each for title and subtitle at ordinary text sizes (two at
    /// accessibility sizes). Set with `.compact()`: the side menu's chats,
    /// where two lines each made a row 100 pt tall and three chats a screen.
    var isCompact = false
    /// A third, small line under the subtitle. Set with `.footnote(_:)`:
    /// the project a search result is filed in.
    var footnoteText: Text?
    @ViewBuilder var leading: () -> Leading
    @DSRoom private var room

    init(
        title: Text,
        subtitle: Text? = nil,
        meta: Text? = nil,
        isSelected: Bool = false,
        @ViewBuilder leading: @escaping () -> Leading
    ) {
        self.title = title
        self.subtitle = subtitle
        self.meta = meta
        self.isSelected = isSelected
        self.leading = leading
    }

    /// At accessibility text sizes the texts get the full width and one
    /// more line each, and the note moves under them: beside a title at
    /// the largest size, "9:41" left room for "A cozy Sunday..." only.
    /// The same on a narrow screen with large text (`DS.Room`).
    private var isLarge: Bool { room.isTight }

    /// Lines for the title and for the subtitle.
    private var lines: Int {
        if isCompact { return isLarge ? 2 : 1 }
        return isLarge ? 3 : 2
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            leading()
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                title
                    .dsText(.bodyStrong)
                    .lineLimit(lines)
                subtitle?
                    .dsText(.detail)
                    .lineLimit(lines)
                footnoteText?
                    .dsText(.meta)
                    .lineLimit(isLarge ? 2 : 1)
                    .padding(.top, DS.Space.xxs)
                if isLarge {
                    meta?.dsText(.meta)
                }
            }
            Spacer(minLength: DS.Space.s)
            if !isLarge {
                meta?.dsText(.meta)
            }
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.m)
        .frame(minHeight: 56)
        .background(isSelected ? DS.Palette.accentSoft : Color.clear, in: DS.shape(DS.Radius.control))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension DSListRow where Leading == EmptyView {
    init(title: Text, subtitle: Text? = nil, meta: Text? = nil, isSelected: Bool = false) {
        self.init(title: title, subtitle: subtitle, meta: meta, isSelected: isSelected) { EmptyView() }
    }
}

extension DSListRow {
    /// The row with one line each for title and subtitle (two at
    /// accessibility text sizes), for long lists where more rows on a
    /// screen matter more than a whole title.
    /// Usage: `DSListRow(title: ..., subtitle: ..., meta: ...).compact()`.
    func compact() -> DSListRow {
        var row = self
        row.isCompact = true
        return row
    }

    /// The row with a third, small line under the subtitle: where the
    /// thing is kept, such as the project of a chat found by search.
    /// Usage: `DSListRow(title: ..., subtitle: ...).footnote(Text(project.name))`.
    func footnote(_ text: Text?) -> DSListRow {
        var row = self
        row.footnoteText = text
        return row
    }
}

// MARK: - Chip and badge

/// A small capsule that names something: the project a chat is in, the
/// model in use, "Recommended". Not a button by itself; as a button's
/// label add `.dsTouchTarget()` around it.
/// Usage: `DSChip("Recommended", systemImage: "checkmark.seal", tint: .success)`.
struct DSChip: View {
    let title: Text
    var systemImage: String?
    var tint: DSTint = .neutral
    @DSRoom private var room

    init(_ title: LocalizedStringKey, systemImage: String? = nil, tint: DSTint = .neutral) {
        self.init(title: Text(title), systemImage: systemImage, tint: tint)
    }

    init(title: Text, systemImage: String? = nil, tint: DSTint = .neutral) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .fontWeight(DS.Symbol.tile)
                    .accessibilityHidden(true)
            }
            // One line; where room is tight (the accessibility sizes, a
            // narrow screen with large text) up to three, so a chip in a
            // narrow place wraps instead of ending in an ellipsis.
            title
                .lineLimit(room.isTight ? 3 : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(tint == .neutral ? DS.Palette.textPrimary : tint.foreground)
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.xs + DS.Space.xxs)
        .background(tint.soft, in: Capsule())
    }
}

/// A count or a one-word tag in the smallest type the system has: the
/// number of chats in a project, "New". Nothing longer.
/// Usage: `DSBadge(Text("\(count)"))`.
struct DSBadge: View {
    let text: Text
    var tint: DSTint = .accent

    init(_ text: Text, tint: DSTint = .accent) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        text
            .font(DS.TextRole.badge.font)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(tint.foreground)
            .padding(.horizontal, DS.Space.s)
            .padding(.vertical, DS.Space.xxs)
            .frame(minWidth: 22)
            .background(tint.soft, in: Capsule())
    }
}

// MARK: - Wrapping row

/// Lays its children out in a line and starts a new line when the next
/// one does not fit: a row of chips or compact buttons that must not be
/// squeezed. An `HStack` of three chips truncates each to "..." at large
/// text sizes or in German; this wraps instead.
/// Usage: `DSFlow { DSChip("Instructions"); DSChip("3 notes"); DSChip("2 files") }`.
struct DSFlow: Layout {
    var spacing: CGFloat = DS.Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, in: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for row in arrange(subviews, in: bounds.width) {
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y),
                    proposal: ProposedViewSize(width: item.width, height: row.height)
                )
            }
        }
    }

    private struct Row {
        var items: [(index: Int, x: CGFloat, width: CGFloat)] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    /// Children keep their own width, but never more than the line's.
    private func arrange(_ subviews: Subviews, in width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let itemWidth = min(ideal.width, width)
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil))
            var row = rows.removeLast()
            let x = row.items.isEmpty ? 0 : row.width + spacing
            if !row.items.isEmpty, x + itemWidth > width {
                rows.append(row)
                var next = Row()
                next.y = row.y + row.height + spacing
                next.items = [(index, 0, itemWidth)]
                next.width = itemWidth
                next.height = size.height
                rows.append(next)
            } else {
                row.items.append((index, x, itemWidth))
                row.width = x + itemWidth
                row.height = max(row.height, size.height)
                rows.append(row)
            }
        }
        return rows
    }
}

// MARK: - Whole words

/// A title set word by word: a word goes to the next line whole, and is
/// broken only when it is wider than a line by itself. In German the
/// system fills a line by breaking the next word ("Umgebung be-",
/// "schreiben", "Bild ana-", "lysieren"), which is right for running
/// text and wrong for the two words of a card's title.
///
/// Give it the title as it is shown, already in the app's language.
/// VoiceOver and the UI tests see one text with the whole title. A title
/// without spaces (Japanese, Chinese) is one `Text`, as before.
/// Usage: `DSWords(title).dsText(.bodyStrong)`.
struct DSWords: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    /// The title's words, each with the space that follows it, so that
    /// the pieces set side by side read as the title did.
    nonisolated static func pieces(of text: String) -> [String] {
        let words = text.split(separator: " ", omittingEmptySubsequences: true)
        return words.enumerated().map { index, word in
            index < words.count - 1 ? word + " " : String(word)
        }
    }

    var body: some View {
        let pieces = Self.pieces(of: text)
        if pieces.count < 2 {
            Text(verbatim: text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            DSFlow(spacing: 0) {
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    Text(verbatim: piece)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // To VoiceOver and to whatever it is the label of, the one
            // text it stands for: as an element of its own it dropped
            // out of the name of the button around it.
            .accessibilityRepresentation {
                Text(verbatim: text)
            }
        }
    }
}

// MARK: - Selection mark

/// The mark at the edge of a row that can be chosen. One of many (a
/// model, a language): a checkmark on the chosen row and nothing on the
/// others. Any number of several (what to set the app up for): a filled
/// or empty circle on every row. Decorative; give the row itself the
/// `.isSelected` trait.
/// Usage: `DSSelectionMark(isOn: picked.contains(task), kind: .multiple)`.
struct DSSelectionMark: View {
    nonisolated enum Kind { case single, multiple }

    let isOn: Bool
    var kind: Kind = .single

    var body: some View {
        Group {
            switch kind {
            case .single:
                Image(systemName: "checkmark")
                    .fontWeight(DS.Symbol.accessory)
                    .foregroundStyle(DS.Palette.accent)
                    .opacity(isOn ? 1 : 0)
            case .multiple:
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? DS.Palette.accent : DS.Palette.textSecondary)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Empty state

/// What a screen shows when it has nothing yet: a symbol, what belongs
/// here, why it is worth having, and the one action that fills it. The
/// same on every screen, so "empty" always looks like an invitation and
/// never like an error.
/// Usage: `DSEmptyState(systemImage: "waveform", title: "No recordings yet",
///     message: "Record a meeting, lecture or appointment.",
///     actionTitle: "Start recording") { start() }`.
struct DSEmptyState: View {
    let systemImage: String
    let title: Text
    var message: Text?
    var actionTitle: Text?
    var action: (() -> Void)?
    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = DS.Size.hero

    init(
        systemImage: String,
        title: LocalizedStringKey,
        message: LocalizedStringKey? = nil,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(
            systemImage: systemImage,
            title: Text(title),
            message: message.map { Text($0) },
            actionTitle: actionTitle.map { Text($0) },
            action: action
        )
    }

    init(systemImage: String, title: Text, message: Text? = nil, actionTitle: Text? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: systemImage)
                // Half as large again at most: at the largest text sizes
                // the room belongs to the words.
                .font(.system(size: min(symbolSize, DS.Size.hero * 1.5), weight: DS.Symbol.hero))
                .foregroundStyle(DS.Palette.brandGradient)
                .accessibilityHidden(true)
                .padding(.bottom, DS.Space.xs)
            title
                .dsText(.title)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            message?
                .dsText(.detail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) { actionTitle }
                    .buttonStyle(.dsPrimary(.compact))
                    .padding(.top, DS.Space.s)
            }
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.vertical, DS.Space.xxl)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Banner

/// A message inside the page that stays until it is dealt with: an error
/// with Try Again, a stalled download, a note that something was saved.
/// One look for all four kinds, with the kind in the symbol and colour.
/// Usage: `DSBanner(.error, message: Text(error.message), actionTitle: Text("Try Again"),
///     action: { retry() }, onDismiss: { errorBanner = nil })`.
struct DSBanner: View {
    nonisolated enum Kind {
        case info, success, warning, error

        var tint: DSTint {
            switch self {
            case .info: return .accent
            case .success: return .success
            case .warning: return .warning
            case .error: return .danger
            }
        }

        var symbol: String {
            switch self {
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "exclamationmark.octagon.fill"
            }
        }
    }

    let kind: Kind
    var title: Text?
    let message: Text
    var actionTitle: Text?
    var action: (() -> Void)?
    var onDismiss: (() -> Void)?

    init(
        _ kind: Kind,
        title: Text? = nil,
        message: Text,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
        self.onDismiss = onDismiss
    }

    /// Only a message: symbol, text and the dismiss cross sit on one
    /// centre line. With a title or an action the symbol stays at the top.
    private var isSingleBlock: Bool {
        title == nil && (actionTitle == nil || action == nil)
    }

    var body: some View {
        HStack(alignment: isSingleBlock ? .center : .top, spacing: DS.Space.m) {
            Image(systemName: kind.symbol)
                .font(.body.weight(DS.Symbol.tile))
                .foregroundStyle(kind.tint.foreground)
                .accessibilityHidden(true)
                .padding(.top, isSingleBlock ? 0 : DS.Space.xxs)

            VStack(alignment: .leading, spacing: DS.Space.xs) {
                title?.dsText(.bodyStrong)
                message
                    .font(DS.TextRole.detail.font)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(action: action) {
                        actionTitle
                            .font(DS.TextRole.detail.font.weight(.semibold))
                            .foregroundStyle(kind.tint.foreground)
                            .dsTouchTarget()
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(DS.Symbol.accessory))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .dsTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Dismiss"))
            }
        }
        .padding(.leading, DS.Space.m)
        .padding(.trailing, onDismiss == nil ? DS.Space.m : 0)
        .padding(.vertical, onDismiss == nil && action == nil ? DS.Space.m : DS.Space.xs)
        .background(kind.tint.soft, in: DS.shape(DS.Radius.control))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Sheet header

/// The top of a sheet that asks for a decision: a symbol, the question,
/// one or two sentences. Centred, with the page's readable width.
/// Usage: `DSSheetHeader(systemImage: "arrow.down.circle", title: Text("Download \(model.name)?"),
///     message: Text(reason))`.
struct DSSheetHeader: View {
    let systemImage: String
    let title: Text
    var message: Text?
    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = DS.Size.hero

    init(systemImage: String, title: Text, message: Text? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
    }

    /// Half as large again at most, like the empty state's symbol.
    private var disc: CGFloat {
        min(symbolSize, DS.Size.hero * 1.5)
    }

    var body: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: systemImage)
                .font(.system(size: disc * 0.5, weight: DS.Symbol.tile))
                .foregroundStyle(DS.Palette.accent)
                .frame(width: disc, height: disc)
                .background(DS.Palette.accentSoft, in: Circle())
                .accessibilityHidden(true)
            title
                .dsText(.title)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            message?
                .dsText(.detail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, DS.Space.xl)
        .padding(.bottom, DS.Space.s)
    }
}

// MARK: - Loading and progress

/// Work whose length is not known: a spinner and what is being done.
/// Read by VoiceOver as one element.
/// Usage: `DSLoadingRow("Reading document...")`.
struct DSLoadingRow: View {
    let text: Text

    init(_ text: LocalizedStringKey) {
        self.text = Text(text)
    }

    init(text: Text) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: DS.Space.s) {
            ProgressView()
                .controlSize(.small)
            text.dsText(.detail)
        }
        .frame(minHeight: DS.Size.touchTarget - DS.Space.m)
        .accessibilityElement(children: .combine)
    }
}

/// Work whose length is known: what it is, a bar, the figures under it,
/// and room for one control (pause, cancel). Three steady lines, so the
/// row keeps its height while the numbers change.
/// Usage: `DSProgressRow(title: Text("Downloading \(name)"), detail: Text("213 MB of 1.8 GB"),
///     progress: fraction) { Button { pause() } label: { Image(systemName: "pause.fill") }
///         .buttonStyle(.dsIcon(.soft)).accessibilityLabel(Text("Pause")) }`.
struct DSProgressRow<Accessory: View>: View {
    let title: Text
    var detail: Text?
    let progress: Double
    @ViewBuilder var accessory: () -> Accessory

    init(title: Text, detail: Text? = nil, progress: Double, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.title = title
        self.detail = detail
        self.progress = progress
        self.accessory = accessory
    }

    var body: some View {
        HStack(spacing: DS.Space.s) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                title
                    .dsText(.detail)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(DS.Palette.accent)
                detail?
                    .dsText(.meta)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(min(max(progress, 0), 1), format: .percent.precision(.fractionLength(0))))
            accessory()
        }
    }
}

extension DSProgressRow where Accessory == EmptyView {
    init(title: Text, detail: Text? = nil, progress: Double) {
        self.init(title: title, detail: detail, progress: progress) { EmptyView() }
    }
}

// MARK: - Wordmark

/// The app's name in the icon's neon. The signature: the top of the side
/// menu, the first-run screen, About. Not a heading style for anything else.
/// Usage: `DSWordmark()`, `DSWordmark(.display)`.
struct DSWordmark: View {
    var role: DS.TextRole = .title

    init(_ role: DS.TextRole = .title) {
        self.role = role
    }

    var body: some View {
        Text(verbatim: "AiGoodbye")
            .font(role.font)
            .fontDesign(.rounded)
            // A name is one word on one line. At the largest text sizes
            // the side menu's header broke it into "Ai-", "Good-", "bye";
            // it shrinks to fit instead.
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .foregroundStyle(DS.Palette.brandGradient)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Sheet toolbar buttons

/// The button that leaves a sheet in which nothing is saved (Search,
/// Recordings, a preview): the system's close button, at the leading
/// edge. Usage: `.toolbar { DSCloseToolbarItem { dismiss() } }`.
struct DSCloseToolbarItem: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .close, action: action)
        }
    }
}

/// The button that commits what a sheet edits (Save, Create, Rename), at
/// the trailing edge, with the system's prominent look. A sheet has
/// either this (plus a close button to cancel) or only a close button.
/// Usage: `.toolbar { DSConfirmToolbarItem("Save", isEnabled: canSave) { save() } }`.
struct DSConfirmToolbarItem: ToolbarContent {
    let title: LocalizedStringKey
    var isEnabled = true
    let action: () -> Void

    init(_ title: LocalizedStringKey, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button(title, systemImage: "checkmark", role: .confirm, action: action)
                // The system fills this button with the tint and draws
                // the checkmark in white. The app's tint is the accent as
                // text, which in Dark Mode is a pale violet: white on it
                // measured about 2:1. The fill that carries white text is
                // `accentFill`, in both appearances.
                .tint(DS.Palette.accentFill)
                .disabled(!isEnabled)
        }
    }
}
