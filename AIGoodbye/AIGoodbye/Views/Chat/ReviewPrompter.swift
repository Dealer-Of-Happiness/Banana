//
//  ReviewPrompter.swift
//  AIGoodbye
//
//  When to ask for an App Store rating. Moved out of ChatView.swift
//  unchanged; the chat, the translator and the recorder all count
//  their completed answers here.
//

import Foundation

// MARK: - Review prompt

/// When to ask for an App Store rating: after a completed answer, once at
/// least five answers have completed on at least two different days, and
/// only once per app version. A paid app with no nag lives on ratings, and
/// until now only unhappy users found the rating page. Counters stay in
/// UserDefaults on the device.
enum ReviewPrompter {
    private static let answersKey = "review.completedAnswers"
    private static let daysKey = "review.answerDays"
    private static let askedVersionKey = "review.askedVersion"

    static func noteCompletedAnswer() {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: answersKey) + 1, forKey: answersKey)
        let today = Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)
        var days = defaults.array(forKey: daysKey) as? [Int] ?? []
        if !days.contains(today) {
            days.append(today)
            // Only "at least two" is ever asked; a week is plenty.
            defaults.set(Array(days.suffix(7)), forKey: daysKey)
        }
    }

    static func shouldAskAfterAnswer() -> Bool {
        let defaults = UserDefaults.standard
        guard let version = currentVersion, defaults.string(forKey: askedVersionKey) != version else {
            return false
        }
        let days = defaults.array(forKey: daysKey) as? [Int] ?? []
        return defaults.integer(forKey: answersKey) >= 5 && days.count >= 2
    }

    static func markAsked() {
        UserDefaults.standard.set(currentVersion, forKey: askedVersionKey)
    }

    private static var currentVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
