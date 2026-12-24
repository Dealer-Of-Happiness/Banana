//
//  TestScreenSize.swift
//  AIGoodbye
//
//  A smaller screen for the UI tests, in debug builds only.
//
//  An iPhone SE with Settings > Display & Brightness > Display Zoom set
//  to "Larger Text" draws its 375 x 667 point screen as 320 x 568 points,
//  enlarged. People with weak eyesight use it together with a large
//  Dynamic Type size, and 4.0 was never looked at that way: tiles two to
//  a row whose titles broke into syllables, a title bar that showed
//  "Neuer C...", a button that said "Diesen Chat be...".
//
//  The Simulator has no Display Zoom switch, and no device of that size
//  exists for iOS 26 (`simctl create` refuses the first iPhone SE). So
//  the app's own window is made that size and enlarged to fill the
//  screen, which is what Display Zoom does: with `AIG_TEST_WIDTH=320`
//  in the launch environment every screen, sheet and cover lays out
//  320 points wide. `AIG_TEST_HEIGHT` sets the height; without it the
//  screen's proportions are kept (568 on the iPhone SE).
//

#if DEBUG
import SwiftUI
import UIKit

/// Placed behind the root view: finds the window and sizes it.
struct TestScreenSize: UIViewRepresentable {
    /// The width asked for, if any. Read once: a launch environment does
    /// not change.
    static let width: CGFloat? = {
        guard let text = ProcessInfo.processInfo.environment["AIG_TEST_WIDTH"],
              let value = Double(text), value >= 200 else { return nil }
        return CGFloat(value)
    }()

    static let height: CGFloat? = {
        guard let text = ProcessInfo.processInfo.environment["AIG_TEST_HEIGHT"],
              let value = Double(text), value >= 300 else { return nil }
        return CGFloat(value)
    }()

    /// The window's size in points for a screen of `screen` points: the
    /// width asked for, and the height that keeps the screen's shape
    /// (whole points, as Display Zoom's 568 is).
    static func windowSize(screen: CGSize, width: CGFloat, height: CGFloat?) -> CGSize {
        guard screen.width > 0, width < screen.width else { return screen }
        let proportional = (screen.height * width / screen.width).rounded(.down)
        return CGSize(width: width, height: height ?? proportional)
    }

    func makeUIView(context: Context) -> TestScreenSizeAnchor { TestScreenSizeAnchor() }
    func updateUIView(_ uiView: TestScreenSizeAnchor, context: Context) {}
}

final class TestScreenSizeAnchor: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
    }

    /// The system lays the window out again when the scene changes (the
    /// keyboard, a call's status bar); the size is put back.
    override func layoutSubviews() {
        super.layoutSubviews()
        apply()
    }

    private func apply() {
        guard let width = TestScreenSize.width, let window, let scene = window.windowScene else { return }
        let screen = scene.screen.bounds.size
        let size = TestScreenSize.windowSize(screen: screen, width: width, height: TestScreenSize.height)
        guard size != screen else { return }
        let scale = screen.width / size.width
        let wanted = CGRect(origin: .zero, size: size)
        // Compared first: setting the same values again would ask for
        // another layout pass, and this is called from one.
        if window.bounds.size != wanted.size { window.bounds = wanted }
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        if window.transform != transform { window.transform = transform }
        // Top edges together, as on the device: the status bar is the
        // system's and stays where it is.
        let center = CGPoint(x: screen.width / 2, y: size.height * scale / 2)
        if window.center != center { window.center = center }
    }
}
#endif
