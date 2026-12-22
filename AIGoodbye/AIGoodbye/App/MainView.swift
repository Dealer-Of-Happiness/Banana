//
//  MainView.swift
//  AIGoodbye
//
//  Main container: the chat, and the conversation list beside or over it.
//
//  Two presentations of one list, chosen by the window's width, never by
//  the device:
//
//  - Compact width (any iPhone, the outer display of iPhone Duo, an iPad
//    Slide Over window): a drawer that slides over the chat and follows
//    the finger during edge swipes.
//  - Regular width (iPad, the inner display of iPhone Duo, a wide iPhone
//    Mirroring window): a sidebar that sits beside the chat, like Mail or
//    Notes, so the larger display shows one more level of the hierarchy
//    instead of the same single column with wider margins.
//
//  Regular width alone is not enough for the sidebar: the window also has
//  to be wide enough that what is left for the chat is a comfortable
//  column. The inner display of iPhone Duo held upright is regular width
//  at 669 pt, and a sidebar there left a 389 pt chat whose toolbar - which
//  on that display shares its row with the status bar - had no room for
//  the title. Below the threshold the drawer is used, as it is on any
//  iPhone, the way NavigationSplitView collapses its sidebar on an iPad
//  held upright.
//
//  The chat is the SAME view in both, in the same place in the hierarchy.
//  That matters more than it looks: an iPhone Duo resizes the window every
//  time it folds, and if the two layouts were two branches of an `if`, a
//  fold would rebuild the chat - dismissing whatever it was presenting,
//  including a recorder in the middle of a meeting.
//

import SwiftUI
import Combine

/// How the conversation list is presented beside a chat: a drawer that
/// slides over it, or a sidebar that sits next to it. `MainView` decides
/// per window and hands the answer down, so the chat's toolbar button
/// toggles the right one without guessing from its size class.
enum ConversationListStyle {
    case drawer
    case sidebar
}

extension EnvironmentValues {
    @Entry var conversationListStyle: ConversationListStyle = .drawer
}

struct MainView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0
    /// Drawer width. The window can be narrower than the drawer: in iPad
    /// Slide Over a fixed 300 pt covers almost everything and pushes the
    /// chat off-screen.
    @State private var menuWidth: CGFloat = 300
    /// Sidebar width, in regular width.
    @State private var sidebarWidth: CGFloat = 320

    /// Narrowest window that gets a sidebar. Leaves the chat at least an
    /// iPhone's width beside a 280 pt sidebar. Just under it: the inner
    /// display of iPhone Duo held upright (669 pt) and half of a 13-inch
    /// iPad in landscape (678 pt); just over: an iPad mini held upright
    /// (744 pt).
    nonisolated static let sidebarMinimumWidth: CGFloat = 700

    /// Whether a window of this size class and width shows the sidebar.
    nonisolated static func usesSidebar(sizeClass: UserInterfaceSizeClass?, width: CGFloat) -> Bool {
        sizeClass == .regular && width >= sidebarMinimumWidth
    }

    /// How far the drawer is currently revealed, combining state and live drag.
    private var drawerReveal: CGFloat {
        let base: CGFloat = appState.showSideMenu ? menuWidth : 0
        return min(max(base + dragOffset, 0), menuWidth)
    }

    var body: some View {
        GeometryReader { geometry in
            let twoPane = Self.usesSidebar(sizeClass: horizontalSizeClass, width: geometry.size.width)
            // On an iPhone Duo folded like a book, the inner display is
            // divided at the hinge. Put the list in one half and the chat
            // in the other, so the divider sits on the fold instead of a
            // column running across it.
            let fold = Self.verticalFold(in: geometry)
            let listWidth: CGFloat = twoPane ? (fold?.listWidth ?? sidebarWidth) : menuWidth
            let chatStart: CGFloat = twoPane ? (fold?.chatStart ?? sidebarWidth) : menuWidth
            let reveal: CGFloat = twoPane ? (appState.showSidebar ? chatStart : 0) : drawerReveal
            // On a Mac the chat always spans the window, and makes room
            // for the sidebar with a leading inset inside its navigation
            // stack (`macSidebarInset`) instead of a narrower frame. macOS moves a navigation bar into the window's own
            // toolbar (the hamburger beside the traffic lights, the title
            // and the model in the title bar) only when the bar spans the
            // window. Beside the sidebar it did not, so the window opened
            // with a second bar inside it and the chat's title twice, and
            // changed to the real toolbar the first time the sidebar was
            // hidden. No effect on iPhone and iPad.
            let chatSpansWindow = DeviceCapability.isMac && twoPane
            let chatWidth = twoPane && !chatSpansWindow ? max(geometry.size.width - reveal, 0) : geometry.size.width
            let chatLeadingInset: CGFloat = chatSpansWindow ? reveal : 0

            ZStack(alignment: .leading) {
                // Laid out at the trailing edge in two-pane mode rather than
                // offset there: safe-area insets follow layout frames, not
                // offsets, so an offset chat kept the leading inset (an
                // empty gutter beside the hinge or the Dynamic Island) and
                // lost the trailing one. The drawer path still offsets,
                // because the chat under an open drawer is dimmed and
                // disabled anyway. Same modifiers in both modes, with
                // different values, so the view's identity never changes.
                ChatView(viewModel: appState.chatViewModel)
                    .environment(\.conversationListStyle, twoPane ? .sidebar : .drawer)
                    // On a Mac, a file or a picture dragged onto the chat
                    // becomes its attachment (no effect on iOS).
                    .macFileDrop(isEnabled: !appState.chatViewModel.isGenerating) { url, _ in
                        await appState.chatViewModel.processSharedFile(url, displayName: url.lastPathComponent)
                    }
                    .environment(\.macSidebarInset, chatLeadingInset)
                    .frame(width: chatWidth)
                    .frame(maxWidth: .infinity, alignment: twoPane ? .trailing : .leading)
                    .offset(x: twoPane ? 0 : reveal)
                    // Not `.disabled`: a disabled chat whose composer had
                    // keyboard focus left the drawer's alerts (New Folder,
                    // Rename) with buttons that ignored taps. The dim overlay
                    // already takes every touch; this only makes sure.
                    .allowsHitTesting(twoPane || !appState.showSideMenu)
                    .accessibilityHidden(!twoPane && appState.showSideMenu)

                // Dimmed overlay while the drawer is open (or being dragged
                // open). Never for the sidebar: the chat stays usable.
                // Hidden from VoiceOver: it was a second "Close menu" beside
                // the drawer's own X, and VoiceOver users also have the
                // escape gesture on the drawer.
                if !twoPane, reveal > 0 {
                    Color.black.opacity(0.3 * (reveal / menuWidth))
                        .ignoresSafeArea()
                        .offset(x: reveal)
                        .onTapGesture {
                            appState.toggleSideMenu()
                        }
                        .accessibilityHidden(true)
                }

                // The list. Hidden from VoiceOver while off-screen - offset
                // views otherwise stay swipe-reachable.
                SideMenuView(isSidebar: twoPane)
                    .frame(width: listWidth)
                    .offset(x: Self.listOffset(
                        reveal: reveal,
                        listWidth: listWidth,
                        leadingInset: geometry.safeAreaInsets.leading
                    ))
                    .accessibilityHidden(reveal == 0)

                // Beside a sidebar the chat reads as the content's card:
                // the list is a surface of its own (`SideMenuView`), and
                // the chat's two corners towards it are rounded, as the
                // system's sidebars are since iPadOS 26. No hairline
                // between the two. The corners are painted over the chat
                // in the list's colour rather than clipped out of it: a
                // clip shape would cut off what the chat draws under the
                // status bar and the home indicator.
                if twoPane, reveal > 0 {
                    VStack(spacing: 0) {
                        SidebarCorner(isTop: true)
                        Spacer(minLength: 0)
                        SidebarCorner(isTop: false)
                    }
                    .frame(width: DS.Radius.panel)
                    .ignoresSafeArea(.container, edges: .vertical)
                    .offset(x: reveal)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { value in
                        // Edge swipes belong to the drawer. A sidebar is
                        // toggled from the toolbar, not dragged.
                        guard !twoPane else { return }
                        // Only react to clearly horizontal drags, and only open
                        // from the left edge, so chat scrolling stays untouched.
                        let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.5
                        guard horizontal else { return }

                        if !appState.showSideMenu {
                            guard value.startLocation.x < 60 else { return }
                            if value.translation.width > 0 {
                                dragOffset = min(value.translation.width, menuWidth)
                            }
                        } else if value.translation.width < 0 {
                            dragOffset = max(value.translation.width, -menuWidth)
                        }
                    }
                    .onEnded { value in
                        guard !twoPane else { return }
                        let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.5
                        // The drawer settles with a spring, or with a short
                        // ease when Reduce Motion is on.
                        withAnimation(DS.Motion.spatial.animation(reduceMotion: reduceMotion)) {
                            defer { dragOffset = 0 }
                            guard horizontal else { return }

                            if !appState.showSideMenu {
                                if value.startLocation.x < 60 {
                                    appState.showSideMenu = value.translation.width > menuWidth / 2
                                }
                            } else {
                                appState.showSideMenu = value.translation.width > -menuWidth / 2
                            }
                        }
                    }
            )
            .onChange(of: geometry.size.width, initial: true) { _, width in
                // Drawer: leave at least 15% of the window showing the chat.
                menuWidth = min(320, max(240, width * 0.85))
                // Sidebar: a third of the window, within reason. On an
                // iPhone Duo folded like a book the inner display divides
                // in two at the hinge; Duo-aware builds refine this so the
                // divider lands on the fold (see `sidebarWidth(for:)`).
                sidebarWidth = Self.sidebarWidth(for: width)
            }
            .onChange(of: twoPane, initial: true) { _, isTwoPane in
                // Crossing from sidebar to drawer, or back, resets the live
                // drag and closes a drawer that would otherwise reappear
                // thrown open over the chat on the smaller display.
                dragOffset = 0
                if isTwoPane, appState.showSideMenu { appState.showSideMenu = false }
                #if targetEnvironment(macCatalyst)
                // The View menu's Show Sidebar has to toggle the right one.
                MacCommandCenter.shared.usesSidebar = isTwoPane
                #endif
            }
        }
        #if targetEnvironment(macCatalyst)
        .macCommandHost()
        #endif
    }

    /// Where the list sits for a given reveal. Hidden means entirely
    /// off-screen, which is not the same as `-listWidth`: the geometry
    /// here starts at the safe area, and in landscape there is a leading
    /// inset beside the Dynamic Island, so a list parked at `-listWidth`
    /// left its last 60 points showing in that strip - a column of
    /// half-buttons down the edge of every landscape screen.
    nonisolated static func listOffset(reveal: CGFloat, listWidth: CGFloat, leadingInset: CGFloat) -> CGFloat {
        guard listWidth > 0 else { return 0 }
        let hidden = -(listWidth + leadingInset)
        let fraction = min(max(reveal / listWidth, 0), 1)
        return hidden * (1 - fraction)
    }

    /// The sidebar's width for a window of `width` points.
    nonisolated static func sidebarWidth(for width: CGFloat) -> CGFloat {
        min(360, max(280, width * 0.34))
    }

    /// Where a hinge divides the window left from right, if one does right
    /// now: the list ends where the fold begins and the chat starts where
    /// it ends. Nil when the display is flat, closed, or folded the other
    /// way (top from bottom), where a side-by-side split makes no sense.
    private static func verticalFold(in geometry: GeometryProxy) -> (listWidth: CGFloat, chatStart: CGFloat)? {
        // A Mac has no hinge, and its SDK does not have the regions.
        #if targetEnvironment(macCatalyst)
        return nil
        #else
        guard #available(iOS 27.1, *) else { return nil }
        let divisions = geometry.reservedRegions(kind: .division)
        guard let fold = divisions.first(where: { $0.frame.height > $0.frame.width }) else { return nil }
        // The frame already includes the region's margins.
        let listWidth = fold.frame.minX
        let chatStart = fold.frame.maxX
        guard listWidth > 200, chatStart < geometry.size.width - 200 else { return nil }
        return (listWidth, chatStart)
        #endif
    }
}

/// The piece between a rounded corner of the chat and the square it is
/// cut from, in the sidebar's colour: laid over the chat's corner, it
/// makes the chat look rounded there. `isTop` is the corner at the top of
/// the chat's leading edge, otherwise the one at the bottom.
private struct SidebarCorner: View {
    let isTop: Bool

    var body: some View {
        Shape(isTop: isTop)
            .fill(DS.Palette.surface)
            .frame(width: DS.Radius.panel, height: DS.Radius.panel)
    }

    private struct Shape: SwiftUI.Shape {
        let isTop: Bool

        func path(in rect: CGRect) -> Path {
            var path = Path()
            // The square's corner towards the sidebar, then the quarter
            // circle that is the chat's rounded edge.
            let corner = CGPoint(x: rect.minX, y: isTop ? rect.minY : rect.maxY)
            let center = CGPoint(x: rect.maxX, y: isTop ? rect.maxY : rect.minY)
            path.move(to: corner)
            path.addLine(to: CGPoint(x: rect.maxX, y: corner.y))
            path.addArc(
                center: center,
                radius: rect.width,
                startAngle: .degrees(isTop ? 270 : 90),
                endAngle: .degrees(180),
                clockwise: isTop
            )
            path.closeSubpath()
            return path
        }
    }
}

#Preview {
    MainView()
        .environmentObject(AppState())
}
