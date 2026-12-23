//
//  PrivacyClaimGuardTests.swift
//  AIGoodbyeTests
//
//  A guard for the app's promise. An absolute sentence about where data
//  is ("never leaves this device", "stored on this device only", "100% on
//  device", "nothing is uploaded") is true only while certain switches
//  are off, so it may be written in one place only: `AppTruth` and
//  `ScreenTruth` (Services/AppFactsTruth*.swift), which say it for the
//  settings as they are.
//
//  This reads every string catalog, in every language, and every string
//  in the Swift sources (the phrase tables of the chat answers are
//  there), and fails with the key when such a sentence is written
//  anywhere else. Before 4.0's review eleven of them were: a project
//  said "all of it stays on this device" with the project in iCloud.
//
//  A sentence that is true whatever the switches say (the Face ID text:
//  the app never sees a face) is listed below with the reason. Adding to
//  that list is a decision to be made with the privacy policy open.
//

import Testing
import Foundation
@testable import AIGoodbye

struct PrivacyClaimGuardTests {

    // MARK: What counts as an absolute claim

    /// English, as the keys of the catalogs and the English rows of the
    /// phrase tables are written.
    static let englishPatterns: [String] = [
        #"100\s?%"#,
        #"\b(never|nothing|not|nobody|no one)\b[^.!?]{0,60}\b(leaves?|left|leaving)\b[^.!?]{0,30}\b(device|iphone|ipad|mac)\b"#,
        #"\b(never|nothing|not)\b[^.!?]{0,40}\b(uploaded|sent anywhere|sent to anyone)\b|\bever uploaded\b"#,
        #"\bstays? on (this|your|the) device\b|\beverything stays\b"#,
        #"\bonly on (this|your|the) device\b|\bon (this|your|the) device only\b|\bstored only\b"#,
        #"\b(entirely|completely|all made|exclusively) on (this|your|the) device\b"#,
        #"\bnothing (here )?(ever )?(connects|goes) to the internet\b|\bno internet access\b"#,
    ]

    /// The two claims every language has a set phrase for: "only on this
    /// device" and "never leaves the device". A translation that says
    /// either under a key whose English does not is found by these.
    static let otherPatterns: [String] = [
        #"nur auf (diesem|deinem|dem) Gerät"#, #"verl(ässt|assen) (dieses|dein|das) Gerät nie"#, #"nie(mals)? (dieses|dein|das) Gerät verl"#,
        #"uniquement sur (cet|votre|ton) appareil"#, #"ne quitte(nt)? jamais"#,
        #"solo en (este|tu) dispositivo"#, #"nunca sale[n]? de"#,
        #"solo su(l)? (questo|tuo) dispositivo"#, #"non lascia(no)? mai"#,
        #"(só|apenas|somente) neste dispositivo"#, #"nunca sa(i|em) d"#,
        #"только на этом устройстве"#, #"никогда не покида"#,
        #"(лише|тільки) на цьому пристрої"#, #"ніколи не залиша"#,
        #"μόνο σε αυτή τη συσκευή"#, #"δεν φεύγ\w* ποτέ"#,
        #"このデバイスに(のみ|だけ)"#, #"デバイスの外に(は)?(何も)?出"#,
        #"이 기기에만"#, #"기기 밖으로 나가지"#, #"기기를 떠나지"#,
        #"只保存在(这台|本|此)设备"#, #"不会离开(这台|此|本)设备"#, #"没有离开这台设备"#,
        #"只會(儲存|存)喺呢部(機|裝置)"#, #"唔會離開呢部裝置"#, #"冇一樣離開過"#,
    ]

    // MARK: What is true whatever the switches say

    /// Catalog keys (and the names of permission texts) that make an
    /// absolute claim and are true in every state, each with why.
    static let alwaysTrue: [String: String] = [
        "NSFaceIDUsageDescription":
            "Face ID is the system's: the app is told yes or no and never receives anything about a face.",
        "NSMicrophoneUsageDescription":
            "Audio is recognized on the device, is never synced and never sent to a paired device (only transcript text is); a backup with audio is a file the user makes.",
        "NSSpeechRecognitionUsageDescription":
            "Says where speech becomes text: recognition is required to be on the device in every state.",
        "Ask the private on-device AI a question. The answer is generated entirely on your device.":
            "A shortcut is answered by a model of this device only (IntentAnswering.choose never picks a model of another device) and never looks anything up; a test below holds that.",
        "Both devices need AiGoodbye and the same Wi-Fi or wired network. Nothing goes to the internet.":
            "Said of the link between the user's devices, which is local network only (cellular is prohibited in DeviceLinkChannel).",
        "It goes straight from one device to the other over your local network, encrypted with a key only your paired devices hold. No server is in between and nothing goes to the internet.":
            "The same: said of the link, and true of it.",
        "Everything stays on this device. Removing the copy from iCloud also turns sync off on your other devices; they keep their data too.":
            "The question before iCloud sync is turned off: says that nothing is deleted from this device, not where data is.",
        "Find any message or chat. Nothing is sent anywhere.":
            "Searching chats reads the store on the device and makes no request in any state.",
        "Waiting for the key from your iCloud Keychain. It arrives by itself once iCloud Keychain is on for this device. Until then nothing here is changed or uploaded.":
            "Says that sync has not started yet.",
    ]

    /// Swift files whose strings are not sentences the app says.
    static let notSentences: [String: String] = [
        "DocumentCheck.swift": "Patterns that read a question about a document (\"100%\" inside a regular expression).",
    ]

    // MARK: Reading the sources

    /// The app's folder in the repository (the tests run in a Simulator,
    /// which reads the Mac's files).
    static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    static let catalogs = [
        "AIGoodbye/Localizable.xcstrings", "AIGoodbye/InfoPlist.xcstrings", "AIGoodbye/AppShortcuts.xcstrings",
        "AiGoodbyeShare/Localizable.xcstrings", "AiGoodbyeShare/InfoPlist.xcstrings", "AiGoodbyeWidgets/Localizable.xcstrings",
    ]

    private static func regexes(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    private static func firstMatch(in text: String, _ regexes: [NSRegularExpression]) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for regex in regexes {
            if let match = regex.firstMatch(in: text, range: range), let found = Range(match.range, in: text) {
                return String(text[found])
            }
        }
        return nil
    }

    /// Every text of one catalog entry, by language ("en" is the key
    /// itself where the catalog gives no English of its own).
    private static func texts(of entry: Any, key: String) -> [String: [String]] {
        var result: [String: [String]] = ["en": [key]]
        guard let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] else { return result }
        func collect(_ value: Any, into list: inout [String]) {
            if let dictionary = value as? [String: Any] {
                if let text = dictionary["value"] as? String { list.append(text) }
                for inner in dictionary.values { collect(inner, into: &list) }
            }
        }
        for (language, value) in localizations {
            var list: [String] = []
            collect(value, into: &list)
            result[language, default: []].append(contentsOf: list)
        }
        return result
    }

    /// A catalog key and a Swift literal as the same text: "%@" and
    /// "%lld" in the one are "\(name)" in the other.
    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: #"%(\d+\$)?(@|lld|d)"#, with: "%", options: .regularExpression)
            .replacingOccurrences(of: #"\\\([^)]*\)"#, with: "%", options: .regularExpression)
            .replacingOccurrences(of: "\\\"", with: "\"")
    }

    private static func swiftFiles() -> [URL] {
        var files: [URL] = []
        for folder in ["AIGoodbye", "AiGoodbyeWidgets", "AiGoodbyeShare"] {
            guard let enumerator = FileManager.default.enumerator(
                at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in enumerator where file.pathExtension == "swift" {
                files.append(file)
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The string literals of a Swift file, without those in comment lines.
    private static func literals(in file: URL) -> [String] {
        // Harmless `try?`: a file that cannot be read has no literals,
        // and the test that counts the files read fails then.
        guard let source = try? String(contentsOf: file, encoding: .utf8),
              let literal = try? NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#) else { return [] }
        var found: [String] = []
        for line in source.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            let range = NSRange(line.startIndex..., in: line)
            for match in literal.matches(in: line, range: range) {
                if let inner = Range(match.range(at: 1), in: line) { found.append(String(line[inner])) }
            }
        }
        return found
    }

    private static func isTruthFile(_ file: URL) -> Bool {
        file.lastPathComponent.hasPrefix("AppFactsTruth")
    }

    // MARK: The guard

    @Test func noAbsolutePrivacyClaimIsWrittenOutsideAppTruth() throws {
        let english = Self.regexes(Self.englishPatterns)
        let others = Self.regexes(Self.otherPatterns)
        #expect(english.count == Self.englishPatterns.count && others.count == Self.otherPatterns.count, "a pattern does not compile")

        let files = Self.swiftFiles()
        #expect(files.count > 150, "the sources were not found at \(Self.sources.path)")
        let truthFiles = files.filter(Self.isTruthFile)
        #expect(truthFiles.count >= 4)
        // What AppTruth and ScreenTruth themselves say.
        let said = Set(truthFiles.flatMap(Self.literals(in:)).map(Self.normalized))
        #expect(said.count > 100)

        // 1. The catalogs: every key whose English, or any translation,
        //    makes such a claim.
        var claimKeys = Set<String>()
        var problems: [String] = []
        var usedReasons = Set<String>()
        var keysRead = 0
        for name in Self.catalogs {
            let data = try Data(contentsOf: Self.sources.appendingPathComponent(name))
            let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try #require(root["strings"] as? [String: Any])
            // A permission text is said by the system for the app, never
            // through AppTruth: each needs its reason.
            let isPermissionText = name.hasSuffix("InfoPlist.xcstrings")
            for (key, entry) in strings {
                keysRead += 1
                let byLanguage = Self.texts(of: entry, key: key)
                var claim: String?
                for (language, texts) in byLanguage.sorted(by: { $0.key < $1.key }) where claim == nil {
                    for text in texts where claim == nil {
                        if let found = Self.firstMatch(in: text, language == "en" ? english : others) {
                            claim = "\(language): \"\(found)\""
                        }
                    }
                }
                guard let claim else { continue }
                claimKeys.insert(Self.normalized(key))
                if Self.alwaysTrue[key] != nil {
                    usedReasons.insert(key)
                } else if isPermissionText || !said.contains(Self.normalized(key)) {
                    problems.append("\(name): \"\(key)\" (\(claim))")
                }
            }
        }
        #expect(keysRead > 1_500, "the catalogs were not read")
        #expect(problems.isEmpty, """
            \(problems.count) absolute privacy claim(s) outside AppTruth. Say each through ScreenTruth for the settings \
            as they are, or, if it is true whatever is switched on, list it in `alwaysTrue` with the reason:
            \(problems.sorted().joined(separator: "\n"))
            """)
        // A reason for a sentence that is gone, or that claims nothing
        // any more, is taken out again.
        let unused = Set(Self.alwaysTrue.keys).subtracting(usedReasons)
        #expect(unused.isEmpty, "listed as always true, but no catalog has such a claim under: \(unused.sorted())")

        // 2. The Swift sources: the phrase tables of the chat answers,
        //    and any string a screen shows without a catalog.
        //    A sentence that `AppTruth.adjusted` rewrites when it is not
        //    true is where it belongs (a test holds table and answer
        //    together); so is a catalog key, which part 1 has judged.
        var rewritten: [String] = []
        for phrases in AppTruth.DevicePhrases.all.values { rewritten += phrases.claims.map(\.says) }
        for phrases in AppTruth.Phrases.all.values { rewritten += phrases.offlineClaims.map(\.says) + [phrases.onlyForModels] }
        var literalProblems: [String] = []
        var literalsRead = 0
        for file in files where !Self.isTruthFile(file) && Self.notSentences[file.lastPathComponent] == nil {
            for literal in Self.literals(in: file) {
                literalsRead += 1
                guard let found = Self.firstMatch(in: literal, english + others) else { continue }
                if claimKeys.contains(Self.normalized(literal)) { continue }
                if rewritten.contains(where: { literal.contains($0) }) { continue }
                literalProblems.append("\(file.lastPathComponent): \"\(literal.prefix(120))\" (\"\(found)\")")
            }
        }
        #expect(literalsRead > 10_000, "the Swift sources were not read")
        #expect(literalProblems.isEmpty, """
            \(literalProblems.count) absolute privacy claim(s) in Swift strings outside AppTruth:
            \(literalProblems.sorted().joined(separator: "\n"))
            """)
    }

    /// The guard would be worth nothing if it could not see: each of the
    /// sentences it was written for is found by a pattern.
    @Test func theGuardFindsTheSentencesItWasWrittenFor() {
        let english = Self.regexes(Self.englishPatterns)
        let others = Self.regexes(Self.otherPatterns)
        let found = [
            "This is what the AI is given in every chat of this project. All of it stays on this device.",
            "Up to 20 files, stored on this device only.",
            "Your Conversations: 100% On Device",
            "Nothing you typed, said, photographed or recorded has left this device.",
            "The transcript, summary and action items are all made on this device - nothing is uploaded.",
            "What you add here is given to the recognizer before each recording and never leaves this device.",
            "Private, on-device AI. Works offline, no subscriptions, your conversations never leave your device.",
            "Off until you turn it on. With it off, nothing here ever connects to the internet.",
            "Memory, documents and the answers the app gives itself stay on this device.",
            "Kept with the chat on this device, never uploaded",
        ]
        for sentence in found {
            #expect(Self.firstMatch(in: sentence, english) != nil, "not found: \(sentence)")
        }
        let translated = [
            "Bis zu 20 Dateien, nur auf diesem Gerät gespeichert.", "ne quitte jamais cet appareil", "guardados solo en este dispositivo",
            "salvati solo su questo dispositivo", "guardados só neste dispositivo", "хранятся только на этом устройстве",
            "зберігаються лише на цьому пристрої", "αποθηκευμένα μόνο σε αυτή τη συσκευή", "このデバイスにのみ保存されます",
            "이 기기에만 저장됩니다", "只保存在这台设备上", "只會存喺呢部裝置",
        ]
        for sentence in translated {
            #expect(Self.firstMatch(in: sentence, others) != nil, "not found: \(sentence)")
        }
        // And it leaves alone what claims nothing.
        for sentence in ["Recordings are kept on this device.", "The AI runs on this device.", "Nothing is stored there.",
                         "Only the model name is sent; never your content.", "Models download once and then work fully offline."] {
            #expect(Self.firstMatch(in: sentence, english) == nil, "found a claim in: \(sentence)")
        }
    }

    /// Why the shortcuts may say "entirely on your device": off the
    /// Simulator a request from outside the app is never given to a model
    /// on another device, whatever the chat is set to and whatever the
    /// shortcut names.
    @Test func aShortcutIsNeverAnsweredByAnotherDevice() {
        let onMac = DeviceLinkClient.modelId(peerId: "a1b2", remoteId: "qwen-27b")
        for appleIntelligence in [false, true] {
            for downloaded in [[], ["qwen-2b"]] as [[String]] {
                for running in [false, true] {
                    for loaded in [nil, "qwen-2b"] as [String?] where loaded == nil || !downloaded.isEmpty {
                        let snapshot = IntentAnswering.EngineSnapshot(
                            appleIntelligenceId: "apple-intelligence", appleIntelligenceAvailable: appleIntelligence,
                            loadedModelId: loaded, selectedModelId: onMac, downloadedModelIds: downloaded,
                            appIsRunning: running, isSimulator: false)
                        for preferred in [nil, onMac] as [String?] {
                            let choice = IntentAnswering.choose(preferred: preferred, in: snapshot)
                            #expect(choice != .use(onMac), "\(snapshot) \(preferred ?? "nil")")
                        }
                    }
                }
            }
        }
    }
}
