//
//  MacSupport.swift
//  AIGoodbye
//
//  What the Mac app (Mac Catalyst, Mac idiom) needs that an iPhone or an
//  iPad does not: a window with a sensible size, controls drawn the way
//  the app draws them, a highlight under the pointer, and files dropped
//  onto the chat or a project.
//
//  The rules (sizes, which files are taken) are plain functions
//  compiled everywhere, so the unit tests cover them on the iOS Simulator
//  too. Everything that touches the screen is compiled for the Mac only,
//  and the view modifiers do nothing on iOS: the iPhone and iPad app is
//  the same as without this file.
//

import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

// MARK: - Window sizes

/// The Mac window: how large it opens, how small it may get, and the size
/// it had last time.
nonisolated enum MacWindow {
    /// A first launch: the sidebar and a chat column at reading width.
    static let defaultSize = CGSize(width: 1120, height: 760)

    /// The narrowest window that still works: the chat alone, with the
    /// list as a drawer, as on an iPhone.
    static let minimumSize = CGSize(width: 480, height: 560)

    /// Larger than any display the window could have been on; a stored
    /// value beyond it is damage, not a size.
    static let maximumSize = CGSize(width: 8000, height: 6000)

    /// UserDefaults key for the size the window had when it last changed.
    static let sizeKey = "macWindowSize"

    /// "1120x760", whole points.
    static func encode(_ size: CGSize) -> String {
        "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    /// The size written by `encode`, or nil when it is missing, unreadable
    /// or out of range.
    static func decode(_ stored: String?) -> CGSize? {
        guard let stored else { return nil }
        let parts = stored.split(separator: "x")
        guard parts.count == 2, let width = Double(parts[0]), let height = Double(parts[1]) else { return nil }
        let size = CGSize(width: width, height: height)
        guard size.width >= minimumSize.width, size.height >= minimumSize.height,
              size.width <= maximumSize.width, size.height <= maximumSize.height else { return nil }
        return size
    }

    /// The size a window opens at: the last one, or the default.
    static func openingSize(stored: String?) -> CGSize {
        decode(stored) ?? defaultSize
    }
}

// MARK: - Dropped files

/// Which dropped items the chat and a project take, judged from the type
/// identifiers the drag offers.
nonisolated enum MacDrop {
    enum Kind: Hashable {
        /// A picture: becomes the chat's image attachment.
        case image
        /// A file read as a document: a PDF, text, a web page, source code.
        case document
    }

    /// The types a drop target registers for.
    static let acceptedTypes: [UTType] = [.image, .pdf, .text, .rtf, .rtfd, .fileURL]

    /// What a dragged item with these type identifiers is to the app, or
    /// nil for something it cannot read (a video, an archive, an app).
    ///
    /// A picture wins over a document: an image dragged out of a browser
    /// offers its web address and a title as text beside the picture.
    static func kind(forTypeIdentifiers identifiers: [String]) -> Kind? {
        let types = identifiers.compactMap { UTType($0) }
        if types.contains(where: { $0.conforms(to: .image) }) { return .image }
        let isDocument = types.contains { type in
            type.conforms(to: .pdf) || type.conforms(to: .text)
                || type.conforms(to: .rtf) || type.conforms(to: .rtfd)
        }
        return isDocument ? .document : nil
    }

    /// The same judgement from a file's name, for a drag that offers only
    /// a reference to the file (as the Finder's can) and no content type.
    static func kind(forFileNamed name: String) -> Kind? {
        let fileExtension = (name as NSString).pathExtension
        guard !fileExtension.isEmpty, let type = UTType(filenameExtension: fileExtension) else { return nil }
        return kind(forTypeIdentifiers: [type.identifier])
    }

    /// The identifier to load the item's bytes with: the first one of the
    /// wanted kind, in the order the drag offers them (its best first).
    static func loadIdentifier(forTypeIdentifiers identifiers: [String], kind: Kind) -> String? {
        identifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            switch kind {
            case .image:
                return type.conforms(to: .image)
            case .document:
                return type.conforms(to: .pdf) || type.conforms(to: .text)
                    || type.conforms(to: .rtf) || type.conforms(to: .rtfd)
            }
        }
    }

    /// A file name for the copy of a dropped item: the name it came with,
    /// reduced to a last path component, or "Dropped file" with the type's
    /// extension when it had none (text dragged out of a page).
    static func fileName(suggested: String?, typeIdentifier: String) -> String {
        let fallbackExtension = UTType(typeIdentifier)?.preferredFilenameExtension ?? "txt"
        let cleaned = (suggested ?? "")
            .components(separatedBy: CharacterSet(charactersIn: "/\\:"))
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "Dropped file.\(fallbackExtension)"
        }
        return (cleaned as NSString).pathExtension.isEmpty ? "\(cleaned).\(fallbackExtension)" : cleaned
    }
}

// MARK: - Text size

/// The Mac's View > Bigger / Smaller / Actual Size.
///
/// An iPhone's text follows the size chosen in the Settings app. A Mac has
/// no such setting for an app made this way: every text style has one
/// fixed size there (13 points for body text), and the system's text
/// sizes change nothing (measured: the window set to the largest
/// accessibility size drew exactly the same). On a large display, or for
/// anyone who reads an iPhone at a larger size, 13 points is small for a
/// long answer. So the window carries its own choice, a step up or down
/// from the Mac's size, kept between launches, and the app's text is set
/// in a font that many times larger.
nonisolated enum MacTextSize {
    /// UserDefaults key for the chosen step.
    static let key = "macTextSizeStep"

    /// How much larger than the Mac's own size each step is, smallest
    /// first: about a point of body text per step near the middle, more
    /// at the top, where the people who go that far need it.
    static let scales: [CGFloat] = [0.85, 0.92, 1, 1.1, 1.2, 1.35, 1.5, 1.7]

    /// Where "Actual Size" is in `scales`.
    static let defaultIndex = 2

    /// The steps that can be chosen: below zero is smaller than the
    /// Mac's own size.
    static let steps = -defaultIndex...(scales.count - 1 - defaultIndex)

    /// A stored step brought into range (a value from a build with more
    /// sizes, or damage, must not index outside the list).
    static func clamped(_ step: Int) -> Int {
        min(max(step, steps.lowerBound), steps.upperBound)
    }

    static func scale(for step: Int) -> CGFloat {
        scales[clamped(step) + defaultIndex]
    }

    static func canGrow(from step: Int) -> Bool { clamped(step) < steps.upperBound }
    static func canShrink(from step: Int) -> Bool { clamped(step) > steps.lowerBound }
    static func bigger(than step: Int) -> Int { clamped(clamped(step) + 1) }
    static func smaller(than step: Int) -> Int { clamped(clamped(step) - 1) }

    /// The step kept from the last launch.
    static func stored(in defaults: UserDefaults = .standard) -> Int {
        clamped(defaults.integer(forKey: key))
    }

    /// A point size at a scale, to the half point: text set at 14.3
    /// points is drawn softer than at 14.5.
    static func points(_ base: CGFloat, scale: CGFloat) -> CGFloat {
        (base * scale * 2).rounded() / 2
    }

    /// The font for a text style at a scale. At the Mac's own size, and
    /// everywhere but on a Mac, nil: the caller keeps the system's style,
    /// which follows Dynamic Type where there is such a thing.
    static func font(
        _ style: UIFont.TextStyle, scale: CGFloat,
        weight: Font.Weight? = nil, design: Font.Design = .default
    ) -> Font? {
        guard scale != 1 else { return nil }
        let base = UIFont.preferredFont(forTextStyle: style)
        // Headline is the one style that is bold by itself.
        let ownWeight: Font.Weight = style == .headline ? .semibold : .regular
        return .system(size: points(base.pointSize, scale: scale), weight: weight ?? ownWeight, design: design)
    }
}

extension EnvironmentValues {
    /// How much larger than its own size the Mac window's text is drawn
    /// (`MacTextSize`). Always 1 on iPhone and iPad.
    @Entry var macTextScale: CGFloat = 1
}

extension EnvironmentValues {
    /// The width of the sidebar the chat's content has to keep clear of
    /// on a Mac, where the chat spans the window under it (`MainView`).
    /// Always 0 on iPhone and iPad.
    @Entry var macSidebarInset: CGFloat = 0
}

extension View {
    /// Keeps the chat's content clear of the Mac's sidebar. Applied
    /// inside the chat's navigation stack: an inset put on the stack from
    /// outside does not reach what the stack shows. Nothing on iPhone
    /// and iPad.
    @ViewBuilder
    func macSidebarInset() -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacSidebarInset())
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct MacSidebarInset: ViewModifier {
    @Environment(\.macSidebarInset) private var inset

    func body(content: Content) -> some View {
        content.padding(.leading, inset)
    }
}
#endif

extension View {
    /// A system text style that also follows the Mac window's text size,
    /// for text outside the design system's roles (a code block). The
    /// same as `.font(.system(style, design: design))` on iPhone and
    /// iPad, and on a Mac at its own size.
    func macScaledFont(_ style: Font.TextStyle, design: Font.Design = .default) -> some View {
        modifier(MacScaledFont(style: style, design: design))
    }
}

private struct MacScaledFont: ViewModifier {
    let style: Font.TextStyle
    let design: Font.Design
    @Environment(\.macTextScale) private var scale

    private var uiStyle: UIFont.TextStyle {
        switch style {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        default: return .body
        }
    }

    func body(content: Content) -> some View {
        content.font(MacTextSize.font(uiStyle, scale: scale, design: design) ?? .system(style, design: design))
    }
}

// MARK: - The window's title

/// What the Mac window is called: the chat in front, so that the Window
/// menu, Mission Control and the Dock's list of windows say which chat
/// this is rather than the app's name a second time.
nonisolated enum MacWindowTitle {
    /// The longest title put in the title bar; a first question can be a
    /// paragraph, and the title bar then pushed the buttons beside it out.
    static let maximumCharacters = 60

    /// - Parameters:
    ///   - chatTitle: the chat's title as the list shows it, or nil with
    ///     no chat open.
    ///   - isPrivate: a private chat is named as one and never by its
    ///     text: the title bar shows in screen sharing and in Mission
    ///     Control, where the chat itself does not.
    static func title(chatTitle: String?, isPrivate: Bool, appName: String, privateName: String) -> String {
        if isPrivate { return privateName }
        let trimmed = (chatTitle ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return appName }
        guard trimmed.count > maximumCharacters else { return trimmed }
        return String(trimmed.prefix(maximumCharacters - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}

// MARK: - Moving between chats from the keyboard

/// Control-Tab and Control-Shift-Tab, as in Messages: the chat below or
/// above the one in front, in the order the sidebar lists them.
nonisolated enum MacChatOrder {
    /// The chat to open, or nil when there is no other one.
    ///
    /// - Parameters:
    ///   - ids: the chats in the list's order, newest first.
    ///   - current: the chat in front, if it is in the list.
    ///   - forward: down the list (older) when true.
    static func neighbour<ID: Equatable>(of current: ID?, in ids: [ID], forward: Bool) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else {
            // Nothing in front (or a chat not in this list): the newest
            // going down, the oldest going up.
            return forward ? ids.first : ids.last
        }
        guard ids.count > 1 else { return nil }
        // Round the ends, as Control-Tab does everywhere.
        let next = (index + (forward ? 1 : ids.count - 1)) % ids.count
        return ids[next]
    }
}

// MARK: - View modifiers (no effect on iPhone and iPad)

extension View {
    /// A light highlight while the pointer is over a row or a card, the
    /// way list rows answer the pointer on a Mac. Nothing on iOS, where
    /// the system's own pointer effects apply.
    @ViewBuilder
    func macHover(cornerRadius: CGFloat = 8) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacHoverHighlight(cornerRadius: cornerRadius))
        #else
        self
        #endif
    }

    /// Takes files dragged in from the Finder or another app, on a Mac.
    /// Each readable one is copied into the app's own temporary folder and
    /// handed to `onFile`; the copy is removed when `onFile` returns.
    @ViewBuilder
    func macFileDrop(
        accepting kinds: Set<MacDrop.Kind> = [.image, .document],
        isEnabled: Bool = true,
        onFile: @escaping (URL, MacDrop.Kind) async -> Void
    ) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacFileDropTarget(kinds: kinds, isEnabled: isEnabled, onFile: onFile))
        #else
        self
        #endif
    }

    /// Controls the way the app draws them everywhere else.
    ///
    /// In the Mac idiom a button, a menu or a switch without a style of
    /// its own gets the Mac's: a push-button bezel behind the label, a
    /// pop-up button with a chevron, a checkbox. The app's buttons bring
    /// their own shapes (the sidebar's cards, the composer's round
    /// buttons), and the bezel was drawn behind every one of them, a box
    /// inside a box. So the iOS defaults are named here once, for the
    /// window and what it presents. Buttons that ask for a style
    /// (`.borderedProminent`, `.plain`) keep it.
    @ViewBuilder
    func macControlStyles() -> some View {
        #if targetEnvironment(macCatalyst)
        self
            .buttonStyle(MacPlainTintedButtonStyle())
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .toggleStyle(.switch)
            // A sheet on a Mac is 470 by 400 points unless it asks for
            // more, which shows three rows of Settings at a time.
            .presentationSizing(.page)
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)

/// The iPhone's default button on a Mac: the label alone, in the accent
/// colour unless it sets its own, dimmed while pressed.
///
/// Not the system's `.borderless`: with that one a menu's label (the
/// composer's plus button) is drawn by the Mac as a small grey glyph,
/// whatever size and colour the label asks for.
struct MacPlainTintedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(configuration.role == .destructive ? DS.Palette.danger : DS.Palette.accent)
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

private struct MacHoverHighlight: ViewModifier {
    let cornerRadius: CGFloat
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        // Over the content, not behind it: some of the rows and cards this
        // is used on have a background of their own.
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.primary.opacity(isHovered && isEnabled ? 0.06 : 0))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
            .onHover { isHovered = $0 }
    }
}

private struct MacFileDropTarget: ViewModifier {
    let kinds: Set<MacDrop.Kind>
    let isEnabled: Bool
    let onFile: (URL, MacDrop.Kind) async -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: MacDrop.acceptedTypes, isTargeted: $isTargeted) { providers in
                guard isEnabled else { return false }
                return MacDropLoader.load(providers, accepting: kinds, onFile: onFile)
            }
            .overlay {
                if isTargeted && isEnabled {
                    // The design system's shape and colours: this was the
                    // one place left that drew its own rounded rectangle
                    // in the system's accent.
                    DS.shape(DS.Radius.control)
                        .strokeBorder(DS.Palette.accent, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                        .background(DS.Palette.accent.opacity(0.08).clipShape(DS.shape(DS.Radius.control)))
                        .padding(DS.Space.s)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// Copies what was dropped into the app's temporary folder and hands the
/// copies on, one after the other.
enum MacDropLoader {
    /// How one dropped item is read.
    private enum Source {
        /// Its bytes, under this type identifier.
        case content(typeIdentifier: String, kind: MacDrop.Kind)
        /// Only a reference to a file: what it is shows in its name.
        case fileReference
    }

    /// True when at least one item may be something the app reads.
    static func load(
        _ providers: [NSItemProvider],
        accepting kinds: Set<MacDrop.Kind>,
        onFile: @escaping (URL, MacDrop.Kind) async -> Void
    ) -> Bool {
        let readable = providers.compactMap { provider -> (NSItemProvider, Source)? in
            let identifiers = provider.registeredTypeIdentifiers
            if let kind = MacDrop.kind(forTypeIdentifiers: identifiers), kinds.contains(kind),
               let identifier = MacDrop.loadIdentifier(forTypeIdentifiers: identifiers, kind: kind) {
                return (provider, .content(typeIdentifier: identifier, kind: kind))
            }
            if identifiers.contains(UTType.fileURL.identifier) {
                return (provider, .fileReference)
            }
            return nil
        }
        guard !readable.isEmpty else { return false }
        Task { @MainActor in
            for (provider, source) in readable {
                let loaded: (URL, MacDrop.Kind)?
                switch source {
                case .content(let typeIdentifier, let kind):
                    loaded = await copy(of: provider, typeIdentifier: typeIdentifier).map { ($0, kind) }
                case .fileReference:
                    loaded = await copyOfReferencedFile(provider, accepting: kinds)
                }
                guard let (copy, kind) = loaded else { continue }
                await onFile(copy, kind)
                // The folder made for this one file, not only the file.
                try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
            }
        }
        return true
    }

    /// A folder of the app's own for one dropped file, and the file's
    /// place in it.
    private nonisolated static func destination(named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("drop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    /// The item as a file of the app's own. The system's file is only
    /// there until the load's completion handler returns, so it is copied
    /// inside the handler.
    private static func copy(of provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                // The dragged file's own name when it has one ("Offer.pdf");
                // the provider's suggestion is often without the extension.
                let original = url.lastPathComponent
                let name = MacDrop.fileName(
                    suggested: original.isEmpty ? suggested : original,
                    typeIdentifier: typeIdentifier
                )
                do {
                    let destination = try destination(named: name)
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// A file the drag only points at. The drop itself is what lets the
    /// sandbox read it; it is copied in while that holds.
    private static func copyOfReferencedFile(
        _ provider: NSItemProvider,
        accepting kinds: Set<MacDrop.Kind>
    ) async -> (URL, MacDrop.Kind)? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL,
                      let kind = MacDrop.kind(forFileNamed: url.lastPathComponent), kinds.contains(kind) else {
                    continuation.resume(returning: nil)
                    return
                }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let destination = try destination(named: url.lastPathComponent)
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: (destination, kind))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

// MARK: - The window

/// Sits invisibly in the window and sets up what only UIKit can reach:
/// the smallest size the window can be dragged to.
struct MacWindowConfigurator: UIViewRepresentable {
    func makeUIView(context: Context) -> MacWindowAnchor { MacWindowAnchor() }
    func updateUIView(_ uiView: MacWindowAnchor, context: Context) {}
}

final class MacWindowAnchor: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let scene = window?.windowScene else { return }
        scene.sizeRestrictions?.minimumSize = MacWindow.minimumSize
        MacCommandCenter.shared.applyWindowTitle(to: scene)
        closeIfSecondWindow(scene)
    }

    /// One window. The chat, its draft and an answer being written belong
    /// to the app, not to a window (`AppState`), so a second window would
    /// show the same chat twice and present every sheet in both. The Dock
    /// menu and the window tab bar can still ask for one; it is closed
    /// again and the first comes forward.
    private func closeIfSecondWindow(_ scene: UIWindowScene) {
        let earlier = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0 !== scene && $0.session.role == .windowApplication }
        guard let earlier else { return }
        UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
        UIApplication.shared.requestSceneSessionActivation(
            earlier.session, userActivity: nil, options: nil, errorHandler: nil
        )
    }
}

extension View {
    /// Remembers the window's size as it changes, for the next launch
    /// (`MacWindow.openingSize`), and holds the window to its minimum.
    func macWindowBehavior() -> some View {
        modifier(MacTextSizeFollower())
            .background(MacWindowConfigurator().accessibilityHidden(true))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                // Not while the window is still being laid out at launch,
                // and not a full-screen or minimized oddity below the floor.
                guard MacWindow.decode(MacWindow.encode(size)) != nil else { return }
                UserDefaults.standard.set(MacWindow.encode(size), forKey: MacWindow.sizeKey)
            }
    }
}

/// Applies the View menu's text size to the window's content: the chat,
/// the sidebar and whatever they present.
///
/// Two kinds of text follow. Text that names no font of its own (a
/// message, the composer, most rows) takes the window's font, set here.
/// Text set through the design system (`dsText`) reads the scale and
/// sizes its own style. Text with a font spelled out in a view stays as
/// it is.
private struct MacTextSizeFollower: ViewModifier {
    @ObservedObject private var center = MacCommandCenter.shared

    func body(content: Content) -> some View {
        let scale = MacTextSize.scale(for: center.textSizeStep)
        content
            .environment(\.macTextScale, scale)
            .transformEnvironment(\.font) { font in
                // Only when a size was chosen: at the Mac's own size the
                // window is exactly as it is without this.
                if let scaled = MacTextSize.font(.body, scale: scale) { font = scaled }
            }
    }
}

extension Scene {
    /// The size the Mac window opens at.
    func macWindowDefaults() -> some Scene {
        let size = MacWindow.openingSize(stored: UserDefaults.standard.string(forKey: MacWindow.sizeKey))
        return defaultSize(width: size.width, height: size.height)
    }
}

/// Whether a sheet, a cover, an alert or a picker is up in any of the
/// app's windows. Menu commands that would open another one wait.
enum MacModalCheck {
    static var isModalUp: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}

#endif
