//
//  MacLiveActivityStandIns.swift
//  AIGoodbye
//
//  A Mac has no Lock Screen activities and no Dynamic Island: the Mac
//  Catalyst SDK marks everything in ActivityKit unavailable, so
//  `LiveActivityCenter` and `LiveActivityAttributes` did not compile for
//  the Mac at all.
//
//  The center's rules (what a recording or a download would show, and how
//  often) are plain logic with unit tests, and the recorder and the
//  downloads call the center whatever the device. So the Mac build keeps
//  all of that and gets these stand-ins for the handful of ActivityKit
//  names the center uses. A declaration in the app's own module is found
//  before one of the same name in an imported framework, so the shared
//  files need no `#if` of their own. The stand-ins report that activities
//  are switched off, which is the path the center already has for a
//  device without them: nothing is ever started.
//
//  Compiled for the Mac only. The widget extension, which draws the real
//  activities, is not part of the Mac app (see the platform filters on
//  the extensions in the project file).
//

#if targetEnvironment(macCatalyst)

import Foundation

nonisolated protocol ActivityAttributes {
    associatedtype ContentState
}

nonisolated struct ActivityContent<State: Sendable>: Sendable {
    var state: State
    var staleDate: Date?

    init(state: State, staleDate: Date?) {
        self.state = state
        self.staleDate = staleDate
    }
}

nonisolated enum ActivityUIDismissalPolicy: Sendable {
    case immediate
    case after(Date)
}

/// Never "enabled" on a Mac.
nonisolated struct ActivityAuthorizationInfo {
    var areActivitiesEnabled: Bool { false }
}

nonisolated enum MacLiveActivityError: Error {
    case unavailable
}

nonisolated final class Activity<Attributes: ActivityAttributes & Sendable>: Sendable where Attributes.ContentState: Sendable {
    /// None were ever started, by this run or an earlier one.
    static var activities: [Activity<Attributes>] { [] }

    static func request(
        attributes: Attributes,
        content: ActivityContent<Attributes.ContentState>,
        pushType: String?
    ) throws -> Activity<Attributes> {
        throw MacLiveActivityError.unavailable
    }

    func update(_ content: ActivityContent<Attributes.ContentState>) async {}

    func end(_ content: ActivityContent<Attributes.ContentState>?, dismissalPolicy: ActivityUIDismissalPolicy) async {}
}

#endif
