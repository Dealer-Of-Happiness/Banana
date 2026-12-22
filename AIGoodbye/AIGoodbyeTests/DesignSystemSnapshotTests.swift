//
//  DesignSystemSnapshotTests.swift
//  AIGoodbyeTests
//
//  Pictures of the design system's components, and of how the chat draws
//  the kinds of answer the Simulator's canned reply cannot produce (a
//  table, a long structured answer), in light and dark and at the largest
//  text size. For looking at, not for comparing pixel by pixel.
//
//  Opt-in, like the design tour, so the regular test run stays fast:
//
//      TEST_RUNNER_AIG_DESIGN_SNAPSHOTS=1 xcodebuild test-without-building ... \
//          -only-testing:AIGoodbyeTests/DesignSystemSnapshotTests
//
//  The pictures go to TEST_RUNNER_AIG_TOUR_DIR, or /tmp/aig/design/before.
//

import Testing
import SwiftUI
import UIKit
@testable import AIGoodbye

@MainActor
struct DesignSystemSnapshotTests {

    nonisolated static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_DESIGN_SNAPSHOTS"] == "1"
    }

    static var directory: URL {
        let path = ProcessInfo.processInfo.environment["AIG_TOUR_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? "/tmp/aig/design/before"
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Lays the view out in a real window of the app, so that controls
    /// backed by UIKit (a progress bar, a spinner) are drawn as they are
    /// on screen, and saves the picture.
    private func snapshot<Content: View>(
        _ name: String,
        size: CGSize,
        style: UIUserInterfaceStyle,
        textSize: DynamicTypeSize = .large,
        @ViewBuilder content: () -> Content
    ) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(rootView: content().environment(\.dynamicTypeSize, textSize))
        host.overrideUserInterfaceStyle = style
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        // One turn of the run loop: lazy content and symbols settle.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let data = try #require(image.pngData())
        try data.write(to: Self.directory.appendingPathComponent("\(name).png"))
    }

    @Test("The component gallery, light, dark and at the largest text size", .enabled(if: isEnabled))
    func gallery() throws {
        try snapshot("ds-gallery-light", size: CGSize(width: 402, height: 2560), style: .light) { DSGallery() }
        try snapshot("ds-gallery-dark", size: CGSize(width: 402, height: 2560), style: .dark) { DSGallery() }
        // At the largest text size, one picture per group of components:
        // a picture taller than about 2700 pt (8192 pixels at 3x) comes
        // out black.
        let groups: [(String, AnyView)] = [
            ("identity", AnyView(DSGalleryIdentity())),
            ("buttons", AnyView(DSGalleryButtons())),
            ("glyphs", AnyView(DSGalleryGlyphs())),
            ("rows", AnyView(DSGalleryRows())),
            ("sliders", AnyView(DSGallerySliders())),
            ("chips", AnyView(DSGalleryChips())),
            ("banners", AnyView(DSGalleryBanners())),
            ("progress", AnyView(DSGalleryProgress())),
            ("empty", AnyView(DSGalleryEmptyState())),
        ]
        for (name, group) in groups {
            try snapshot(
                "ds-gallery-axxxl-\(name)",
                size: CGSize(width: 402, height: 2600),
                style: .light,
                textSize: .accessibility5
            ) {
                ScrollView { group.padding(.vertical, DS.Space.l) }
                    .background(DS.Palette.background)
            }
        }
        try snapshot("ds-gallery-ipad", size: CGSize(width: 1024, height: 2560), style: .light) { DSGallery() }
        for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            try snapshot("ds-palette-\(name)", size: CGSize(width: 402, height: 1900), style: style) {
                ScrollView { DSGalleryPalette().padding(.vertical, DS.Space.l) }
                    .background(DS.Palette.background)
            }
        }
    }

    @Test("The reference screen (Knowledge Library), empty and with documents", .enabled(if: isEnabled))
    func referenceScreen() async throws {
        let library = KnowledgeLibrary.shared
        // Only on a library with nothing in it: the test adds documents
        // and removes them again, and must never touch one that somebody
        // filled by hand.
        guard library.documents.isEmpty else { return }
        let state = AppState.shared ?? AppState()
        let phone = CGSize(width: 402, height: 874)

        try snapshot("reference-library-empty-light", size: phone, style: .light) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }
        try snapshot("reference-library-empty-dark", size: phone, style: .dark) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }

        let names = [
            "Mietvertrag Lindau.pdf",
            "Reise an den Bodensee.txt",
            "Hausordnung.pdf",
            "Notes on the ferry timetable from Konstanz to Meersburg and back.md",
        ]
        var added: [LibraryDocument] = []
        for name in names {
            let text = String(repeating: "The ferry leaves Konstanz at a quarter past nine. ", count: 220)
            added.append(try await library.add(name: name, fullText: text))
        }
        try snapshot("reference-library-light", size: phone, style: .light) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }
        try snapshot("reference-library-dark", size: phone, style: .dark) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }
        try snapshot(
            "reference-library-axxxl",
            size: CGSize(width: 402, height: 2600),
            style: .light,
            textSize: .accessibility5
        ) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }
        try snapshot("reference-library-ipad", size: CGSize(width: 1024, height: 900), style: .light) {
            NavigationStack { KnowledgeLibraryView() }.environmentObject(state)
        }
        for document in added { library.delete(document) }
    }

    private static let tableAnswer = """
    Here are the three plans side by side.

    | Plan | Price | Storage | Best for |
    |------|-------|---------|----------|
    | Basic | 4 € | 50 GB | One person |
    | Family | 9 € | 200 GB | Up to five people |
    | Studio | 19 € | 2 TB | Photographers and video |

    ## What to pick

    1. If you only back up a phone, **Basic** is enough for years of photos at the usual size.
    2. Sharing with your family is cheaper than three Basic plans from the second person on.
    3. Studio only pays off with raw photos or video.

    > Prices are per month and include tax.

    ```swift
    let plans = ["Basic": 4, "Family": 9, "Studio": 19]
    print(plans.sorted { $0.value < $1.value }.map(\\.key).joined(separator: ", "))
    ```
    """

    @Test("How the chat draws a table, a numbered list, a quote and code", .enabled(if: isEnabled))
    func markdown() throws {
        for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            try snapshot("chat-markdown-table-\(name)", size: CGSize(width: 402, height: 1000), style: style) {
                ScrollView {
                    VStack(alignment: .leading) {
                        HStack {
                            MarkdownText(content: Self.tableAnswer)
                                .padding(12)
                                .background(Color(.systemGray5))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            Spacer(minLength: 60)
                        }
                    }
                    .padding()
                }
                .background(Color(.systemBackground))
            }
        }
    }
}
