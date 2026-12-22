//
//  MacDebugRemote.swift
//  AIGoodbye
//
//  Drives the Mac app from the command line, for checks on a Mac nobody
//  is sitting at: a locked screen gives no window pictures and no way to
//  press a key, so the app takes its own pictures and carries out simple
//  commands read from a file.
//
//  AIG_REMOTE_DIR names a folder. A file `commands.txt` put there is run
//  line by line and then renamed to `commands.done`:
//
//      shot mac-01-chat          picture of the window into the folder
//      menu chooseModel          a menu bar command (see MacCommand)
//      route translate           a deep link's screen (see AppState.Route)
//      settings | sidebar | private | newchat | newwindow | dismiss
//      minimize | unminimize     the window into the Dock and back
//      chat 0                    open the nth chat of the list
//      model qwen35-08b-8bit     select a model by id
//      type Why is the sky blue? text into the composer
//      send                      send the composer's message
//      return                    a line break typed into the focused field
//      attach /path/to/file      attach a file as the chat does a shared one
//      dump name                 chat and engine state into name.txt
//      sleep 2                   wait, in seconds
//
//  Debug builds for the Mac only. Nothing of this exists in the app
//  people install.
//

#if DEBUG && targetEnvironment(macCatalyst)

import SwiftUI
import UIKit
import VisionKit

enum MacDebugRemote {
    private static var started = false

    static func startIfAsked(appState: AppState) {
        guard !started,
              let path = ProcessInfo.processInfo.environment["AIG_REMOTE_DIR"], !path.isEmpty else { return }
        started = true
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        Task { @MainActor in
            while true {
                try? await Task.sleep(for: .milliseconds(400))
                let file = folder.appendingPathComponent("commands.txt")
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                try? FileManager.default.removeItem(at: file)
                for line in text.split(separator: "\n") {
                    await run(String(line), appState: appState, folder: folder)
                }
                try? Data().write(to: folder.appendingPathComponent("commands.done"))
            }
        }
    }

    private static func run(_ line: String, appState: AppState, folder: URL) async {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard let verb = parts.first else { return }
        let argument = parts.count > 1 ? parts[1] : ""
        let center = MacCommandCenter.shared
        let chat = appState.chatViewModel
        switch verb {
        case "shot":
            shoot(named: argument, into: folder)
        case "menu":
            if let command = command(named: argument) { center.send(command) }
        case "route":
            if let route = AppState.Route(host: argument) { center.open(route) }
        case "settings":
            center.openSettings()
        case "sidebar":
            center.toggleList()
        case "private":
            center.newPrivateChat()
        case "newchat":
            center.newChat()
        case "chat":
            // The nth chat of the list, counted from the newest.
            let chats = appState.conversationManager.conversations
            if let index = Int(argument), chats.indices.contains(index) { appState.currentConversation = chats[index] }
        case "minimize", "unminimize":
            // Through AppKit by name: UIKit has no way to minimize.
            if let appClass = NSClassFromString("NSApplication") as? NSObject.Type,
               let app = appClass.value(forKey: "sharedApplication") as? NSObject,
               let macWindows = app.value(forKey: "windows") as? [NSObject] {
                let selector = NSSelectorFromString(verb == "minimize" ? "miniaturize:" : "deminiaturize:")
                for macWindow in macWindows where macWindow.responds(to: selector) {
                    macWindow.perform(selector, with: nil)
                }
            }
        case "newwindow":
            // What the Dock's New Window does; the app keeps to one.
            UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil, options: nil, errorHandler: nil)
        case "dismiss":
            for window in windows { window.rootViewController?.dismiss(animated: false) }
        case "model":
            if let model = AIModel.model(withId: argument) { appState.engine.select(model) }
        case "type":
            chat.inputText = argument
        case "return":
            // What the Return key ends in for a text view: a line break
            // typed into whichever field has the keyboard.
            for window in windows {
                if let field = firstResponder(in: window) as? UIKeyInput { field.insertText("\n") }
            }
        case "send":
            Task { await chat.sendMessage() }
        case "attach":
            let url = URL(fileURLWithPath: argument)
            await chat.processSharedFile(url, displayName: url.lastPathComponent)
        case "dump":
            dump(named: argument, appState: appState, folder: folder)
        case "sleep":
            try? await Task.sleep(for: .seconds(Double(argument) ?? 1))
        default:
            break
        }
    }

    private static func command(named name: String) -> MacCommand? {
        switch name {
        case "chooseModel": return .chooseModel
        case "importFile": return .importFile
        case "exportMarkdown": return .exportMarkdown
        case "exportPDF": return .exportPDF
        case "renameChat": return .renameChat
        case "clearChat": return .clearChat
        case "newProject": return .newProject
        case "searchChats": return .searchChats
        case "recordings": return .recordings
        case "sendFeedback": return .sendFeedback
        default: return nil
        }
    }

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
    }

    /// The app's own picture of its window: the view hierarchy drawn into
    /// an image. The Mac's title bar and menu bar are not part of it. A
    /// sheet is a window of its own on a Mac, so the topmost presented
    /// screen is drawn separately and laid over the middle of the picture,
    /// about where the system shows it.
    private static func shoot(named name: String, into folder: URL) {
        guard let window = windows.first(where: { !$0.isHidden && $0.windowLevel == .normal }) ?? windows.first else { return }
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        let sheet: UIView? = (top !== window.rootViewController && top?.view.window !== window) ? top?.view : nil

        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { context in
            draw(window, in: window.bounds, context: context)
            if let sheet {
                let size = sheet.bounds.size
                let origin = CGPoint(
                    x: (window.bounds.width - size.width) / 2,
                    y: max(0, (window.bounds.height - size.height) / 2)
                )
                // The sheet's own window gives it a background; a view
                // without one of its own would be drawn see-through.
                let frame = CGRect(origin: origin, size: size)
                UIColor.systemBackground.resolvedColor(with: sheet.traitCollection).setFill()
                UIBezierPath(roundedRect: frame, cornerRadius: 12).fill()
                context.cgContext.saveGState()
                UIBezierPath(roundedRect: frame, cornerRadius: 12).addClip()
                context.cgContext.translateBy(x: origin.x, y: origin.y)
                draw(sheet, in: sheet.bounds, context: context)
                context.cgContext.restoreGState()
            }
        }
        try? image.pngData()?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    private static func draw(_ view: UIView, in bounds: CGRect, context: UIGraphicsImageRendererContext) {
        if !view.drawHierarchy(in: bounds, afterScreenUpdates: true) {
            view.layer.render(in: context.cgContext)
        }
    }

    private static func dump(named name: String, appState: AppState, folder: URL) {
        let chat = appState.chatViewModel
        let engine = appState.engine
        var lines: [String] = []
        lines.append("home: \(NSHomeDirectory())")
        lines.append("modelsRoot: \(ModelManager.shared.hubModelsRoot.path)")
        lines.append("isMac: \(DeviceCapability.isMac) catalyst: \(ProcessInfo.processInfo.isMacCatalystApp)")
        lines.append("idiom: \(UIDevice.current.userInterfaceIdiom.rawValue) ramGB: \(DeviceCapability.physicalMemoryGB)")
        lines.append("modelBudgetGB: \(DeviceCapability.modelMemoryBudgetGB) gpuWorkingSetGB: \(String(describing: DeviceCapability.macGPUWorkingSetGB))")
        lines.append("camera(UIImagePicker): \(UIImagePickerController.isSourceTypeAvailable(.camera)) scanner: \(VNDocumentCameraViewController.isSupported)")
        lines.append("window: \(windows.map { "\($0.bounds.size)" })")
        if let window = windows.first, let scene = window.windowScene {
            lines.append("screen: \(scene.screen.bounds.size) scale: \(scene.screen.scale) systemFrame: \(scene.effectiveGeometry.systemFrame)")
            lines.append("bodyFont: \(UIFont.preferredFont(forTextStyle: .body).pointSize) category: \(window.traitCollection.preferredContentSizeCategory.rawValue) safeTop: \(window.safeAreaInsets.top)")
        }
        lines.append("modalUp: \(MacModalCheck.isModalUp) usesSidebar: \(MacCommandCenter.shared.usesSidebar) scenes: \(UIApplication.shared.connectedScenes.count) sessions: \(UIApplication.shared.openSessions.count)")
        lines.append("appState: \(UIApplication.shared.applicationState.rawValue) scenes: \(UIApplication.shared.connectedScenes.map { $0.activationState.rawValue })")
        lines.append("selectedModel: \(engine.selectedModel.id) status: \(engine.status)")
        lines.append("usableModels: \(MacCommandCenter.shared.usableModels.map(\.id))")
        lines.append("fitting: \(AIModel.allModels.map { "\($0.id)=\($0.fitsThisDevice() ? "fits" : "too large")/\($0.isDownloaded ? "on disk" : "absent")" })")
        lines.append("conversation: \(appState.currentConversation?.displayTitle ?? "none") incognito: \(appState.currentConversation?.isIncognito ?? false)")
        let focused = windows.compactMap { firstResponder(in: $0) }.first
        lines.append("firstResponder: \(focused.map { String(describing: type(of: $0)) } ?? "none") input: '\(chat.inputText)'")
        lines.append("pendingImage: \(chat.pendingImage != nil) pendingDocument: \(chat.pendingDocumentName ?? "none")")
        lines.append("isGenerating: \(chat.isGenerating) error: \(chat.errorBanner?.message ?? "none")")
        lines.append("streaming: \(chat.streamingText ?? "nil")")
        for message in chat.messages {
            lines.append("[\(message.role)] \(message.content)")
        }
        // Every window, the screens presented over them, and their
        // navigation bars: a bar that is missing or empty on the Mac is a
        // screen with no way out.
        var seen: [UIWindow] = []
        for window in windows {
            var controller = window.rootViewController
            while let current = controller {
                if let host = current.view.window, !seen.contains(host) { seen.append(host) }
                controller = current.presentedViewController
            }
        }
        if let scene = windows.first?.windowScene, let titlebar = scene.titlebar {
            let items = titlebar.toolbar?.items.map { "\($0.itemIdentifier.rawValue)|\($0.label)|\($0.title)" } ?? []
            lines.append("titlebar: title '\(scene.title ?? "")' titleHidden \(titlebar.titleVisibility == .hidden) toolbar \(titlebar.toolbar != nil) visible \(titlebar.toolbar?.isVisible ?? false) items \(items)")
        }
        // The Mac's own windows, through AppKit by name (UIKit does not
        // show them): in the Mac idiom a navigation bar that spans the
        // top of the window is moved into the window's toolbar.
        if let appClass = NSClassFromString("NSApplication") as? NSObject.Type,
           let app = appClass.value(forKey: "sharedApplication") as? NSObject,
           let macWindows = app.value(forKey: "windows") as? [NSObject] {
            for macWindow in macWindows {
                let toolbar = macWindow.value(forKey: "toolbar") as? NSObject
                let items = (toolbar?.value(forKey: "items") as? [NSObject])?.map {
                    "\($0.value(forKey: "itemIdentifier") ?? "")|\($0.value(forKey: "label") ?? "")"
                } ?? []
                lines.append("mac window '\(macWindow.value(forKey: "title") ?? "")' \(type(of: macWindow)) visible \(macWindow.value(forKey: "visible") ?? "") frame \(macWindow.value(forKey: "frame") ?? "") toolbar \(toolbar != nil) items \(items)")
            }
            if let menu = app.value(forKey: "mainMenu") as? NSObject,
               let menus = menu.value(forKey: "itemArray") as? [NSObject] {
                for top in menus {
                    guard let submenu = top.value(forKey: "submenu") as? NSObject,
                          let items = submenu.value(forKey: "itemArray") as? [NSObject] else { continue }
                    let described = items.map { item -> String in
                        if (item.value(forKey: "separatorItem") as? Bool) == true { return "-" }
                        let key = item.value(forKey: "keyEquivalent") as? String ?? ""
                        let mask = item.value(forKey: "keyEquivalentModifierMask") as? UInt ?? 0
                        var keys = ""
                        if mask & (1 << 18) != 0 { keys += "ctrl+" }
                        if mask & (1 << 19) != 0 { keys += "opt+" }
                        if mask & (1 << 17) != 0 { keys += "shift+" }
                        if mask & (1 << 20) != 0 { keys += "cmd+" }
                        let enabled = (item.value(forKey: "enabled") as? Bool) == true
                        let state = (item.value(forKey: "state") as? Int) == 1 ? " (on)" : ""
                        return "\(item.value(forKey: "title") ?? "")\(state)\(key.isEmpty ? "" : " [\(keys)\(key)]")\(enabled ? "" : " (off)")"
                    }
                    lines.append("menu \(top.value(forKey: "title") ?? ""): \(described.joined(separator: "; "))")
                }
            }
        }
        for window in seen {
            lines.append("window \(window.bounds.size) level \(window.windowLevel.rawValue) hidden \(window.isHidden)")
            for bar in navigationBars(in: window) {
                let frame = bar.convert(bar.bounds, to: window)
                let titles = bar.items?.map { item in
                    let left = (item.leftBarButtonItems ?? []).map { $0.title ?? $0.accessibilityLabel ?? "item" }
                    let right = (item.rightBarButtonItems ?? []).map { $0.title ?? $0.accessibilityLabel ?? "item" }
                    return "\(item.title ?? "untitled") left\(left) right\(right)"
                } ?? []
                lines.append("  bar \(frame) hidden \(bar.isHidden) alpha \(bar.alpha) \(titles)")
            }
        }
        try? lines.joined(separator: "\n").write(
            to: folder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8
        )
    }

    private static func firstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for subview in view.subviews {
            if let found = firstResponder(in: subview) { return found }
        }
        return nil
    }

    private static func navigationBars(in view: UIView) -> [UINavigationBar] {
        var found: [UINavigationBar] = []
        if let bar = view as? UINavigationBar { found.append(bar) }
        for subview in view.subviews { found += navigationBars(in: subview) }
        return found
    }
}

#endif
