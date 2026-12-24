//
//  AboutView.swift
//  AIGoodbye
//
//  About & Legal: what the app is, which build this is, what it promises,
//  and the links. It reuses the shared LegalText copy, so Settings and
//  onboarding never drift apart.
//
//  Each promise shows its title and first sentence; the rest opens with
//  "Read More". The cards used to carry up to thirteen lines of grey text
//  each, which is a page nobody reads, and the links under them were 30 pt
//  rows of small type (docs-internal/DESIGN_AUDIT.md, C-18).
//

import SwiftUI

struct AboutView: View {
    private let appVersion =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// The build number, so a support email can say exactly which build.
    private let buildNumber =
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

    private static let privacyURL = URL(string: "https://aigoodbye.ai/privacy-policy.html")
    private static let termsURL = URL(string: "https://aigoodbye.ai/terms.html")
    /// Opens the App Store's "Write a Review" sheet for this app.
    private static let reviewURL = URL(string: "itms-apps://apps.apple.com/app/id6757513032?action=write-review")
    private static let siteURL = URL(string: "https://aigoodbye.ai")
    private static let mailURL = URL(string: "mailto:\(FeedbackMail.address)")

    /// The promises whose full text is showing, by their title.
    @State private var expanded: Set<String>
    @Environment(\.dsAnimate) private var animate
    /// The logo, a little larger than a hero symbol (64 pt), grows with
    /// the text as those do.
    @ScaledMetric(relativeTo: .title2) private var logoSize: CGFloat = DS.Size.hero + DS.Space.s

    /// - Parameter showsFullText: every card open from the start. The
    ///   first-run screen's "Read More" leads here to read all of it
    ///   before agreeing, so that is the default; Settings opens it
    ///   with the cards closed.
    init(showsFullText: Bool = true) {
        _expanded = State(initialValue: showsFullText ? Set(LegalText.sections.map(\.title)) : [])
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                ForEach(Self.promises, id: \.title) { section in
                    promise(section)
                }
            }

            Section {
                links
            }
        }
        .navigationTitle("About & Legal")
        .dsFittedBarTitle("About & Legal")
        // Solid once the text is large: see `dsSolidBar`.
        .dsSolidBar()
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: DS.Space.s) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: logoSize, height: logoSize)
                // The icon's own corner, so the black square reads as the
                // app's icon and not as a box on the page.
                .clipShape(DS.shape(logoSize * 0.225))
                .accessibilityHidden(true)
                .padding(.bottom, DS.Space.xs)

            DSWordmark()

            Text("Version \(appVersion) (\(buildNumber))")
                .dsText(.meta)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.s)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Promises

    /// Every section of the legal text but its last, Contact (the order
    /// is `LegalText.sections`' own promise): the website and the address
    /// are the two rows right under the cards, and the page had two
    /// things called "Contact".
    private static var promises: [(title: String, body: String, icon: String)] {
        Array(LegalText.sections.dropLast())
    }

    private func promise(_ section: (title: String, body: String, icon: String)) -> some View {
        let parts = AboutText.split(section.body)
        let isOpen = expanded.contains(section.title)
        return SettingsTileHeader {
            DSIconTile(section.icon, size: DS.Size.featureTile)
        } text: {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(verbatim: section.title)
                        .dsText(.sectionTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: isOpen ? section.body : parts.first)
                        .dsText(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // One element: the title and what is showing of its text.
                .accessibilityElement(children: .combine)

                if !parts.rest.isEmpty {
                    Button {
                        animate(.standard) {
                            if isOpen {
                                expanded.remove(section.title)
                            } else {
                                expanded.insert(section.title)
                            }
                        }
                    } label: {
                        (isOpen ? Text("Show Less") : Text("Read More"))
                            .font(DS.TextRole.detail.font.weight(.semibold))
                            .foregroundStyle(DS.Palette.accent)
                            .frame(minHeight: DS.Size.touchTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    // Only the words are the button: with the list's own
                    // style the whole row would be.
                    .buttonStyle(.plain)
                    // Which text it opens: "Read More" five times over
                    // tells a VoiceOver user nothing.
                    .accessibilityLabel(Text(verbatim: (isOpen ? L10n.text("Show Less") : L10n.text("Read More")) + ": " + section.title))
                }
            }
        }
        .padding(.vertical, DS.Space.xs)
    }

    // MARK: - Links

    @ViewBuilder
    private var links: some View {
        if let url = Self.privacyURL {
            link("Privacy Policy", symbol: "hand.raised", to: url)
        }
        if let url = Self.termsURL {
            link("Terms of Use", symbol: "doc.text", to: url)
        }
        if let url = Self.reviewURL {
            link("Rate AiGoodbye", symbol: "star", to: url)
        }
        if let url = Self.siteURL {
            link(title: Text(verbatim: "aigoodbye.ai"), symbol: "globe", to: url)
        }
        if let url = Self.mailURL {
            // The address under a word: as the row's title it was too
            // long for a line and broke after "dealerofhappiness.".
            link(title: Text("Contact"), detail: Text(verbatim: FeedbackMail.address), symbol: "envelope", to: url)
        }
    }

    private func link(_ title: LocalizedStringKey, symbol: String, to url: URL) -> some View {
        link(title: Text(title), symbol: symbol, to: url)
    }

    /// A row that leaves the app, marked as one by the arrow at its
    /// trailing edge. A full settings row: the links used to be 30 pt tall.
    private func link(title: Text, detail: Text? = nil, symbol: String, to url: URL) -> some View {
        Link(destination: url) {
            DSSettingsRow(
                title: title,
                systemImage: symbol,
                tint: .neutral,
                detail: detail,
                value: Text(Image(systemName: "arrow.up.right"))
            )
        }
        // The arrow is drawn, not spoken: the link trait says it.
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? Text(verbatim: ""))
    }
}

/// The first sentence of a paragraph and what follows it, for a card that
/// shows only the first until it is opened. Pure, so it can be tested in
/// every script the app is translated into.
nonisolated enum AboutText {

    /// - Returns: `first` ends with its full stop; `rest` is empty when
    ///   the paragraph is one sentence.
    static func split(_ paragraph: String) -> (first: String, rest: String) {
        let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            // Chinese and Japanese end a sentence without a space after it.
            if "。！？".contains(character) {
                return cut(text, after: index)
            }
            // A full stop counts when a space follows it: "aigoodbye.ai"
            // and "Qwen3.5" in the middle of a sentence do not end it.
            if ".!?".contains(character), next < text.endIndex, text[next] == " " {
                return cut(text, after: index)
            }
            index = next
        }
        return (text, "")
    }

    private static func cut(_ text: String, after index: String.Index) -> (first: String, rest: String) {
        let first = String(text[...index])
        let rest = text[text.index(after: index)...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (first, rest)
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
