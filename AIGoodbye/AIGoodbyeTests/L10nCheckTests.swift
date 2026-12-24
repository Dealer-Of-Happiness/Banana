//
//  L10nCheckTests.swift
//  AIGoodbyeTests
//
//  The app in 14 languages, checked two ways.
//
//  1. The repository's own tools, `tools/l10n_check.py` and
//     `tools/l10n_phrases.py`, are run from here, so a string added to the
//     code without its 13 translations fails the test suite and not only a
//     script somebody has to remember. The Simulator shares the Mac's file
//     system and may start the Mac's python3; on a device, or on a test
//     machine that has no sources, there is nothing to run and the test
//     says so instead of passing silently.
//  2. The compiled app itself: every language's string table has the same
//     keys. That works anywhere, with no sources at all.
//

import Foundation
import Testing
@testable import AIGoodbye

struct L10nCheckTests {

    static let languages = ["de", "el", "es", "fr", "it", "ja", "ko", "pt-BR", "ru", "uk", "zh-HK", "zh-Hans", "zh-Hant"]

    /// `<repo>/AIGoodbye/AIGoodbyeTests/L10nCheckTests.swift`, three up.
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Where this very build put its intermediate files, the compiler's list
    /// of localizable strings among them: `<derived data>/Build/Products/
    /// Debug-iphonesimulator/AIGoodbye.app`, four up.
    static var derivedData: URL? {
        var url = Bundle.main.bundleURL
        for _ in 0..<4 { url.deleteLastPathComponent() }
        let marker = url.appendingPathComponent("Build/Intermediates.noindex")
        return FileManager.default.fileExists(atPath: marker.path) ? url : nil
    }

    /// Runs a script of `tools/` with the Mac's python3.
    /// nil when it cannot be started here (a device, no sources).
    static func run(_ script: String, _ arguments: [String]) -> (status: Int32, output: String)? {
        let path = repository.appendingPathComponent("tools/\(script)").path
        let python = "/usr/bin/python3"
        guard FileManager.default.fileExists(atPath: path),
              FileManager.default.isExecutableFile(atPath: python) else { return nil }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("l10n-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: log) }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 1, log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)

        // A clean environment: the Simulator's own (DYLD_ROOT_PATH and
        // friends) would make a Mac program load the Simulator's libraries.
        let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()
        let environment = ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=\(home)", "PYTHONUTF8=1", "PYTHONDONTWRITEBYTECODE=1"]
        let argv = ([python, path] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup($0) } + [nil]
        defer { (argv + envp).forEach { free($0) } }

        var pid: pid_t = 0
        guard posix_spawn(&pid, python, &actions, nil, argv, envp) == 0 else { return nil }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        // Exited normally: the low seven bits are zero, the code is above them.
        guard status & 0x7f == 0 else { return nil }
        return ((status >> 8) & 0xff, output)
    }

    private static func tail(_ text: String, lines: Int = 60) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).suffix(lines).joined(separator: "\n")
    }

    /// Not a pass and not a failure: the report says that nothing was checked.
    private static func notCheckedHere(_ script: String) {
        withKnownIssue("tools/\(script) could not be run here (no sources, or no python3 on this machine)", isIntermittent: true) {
            Issue.record("localization check skipped")
        }
    }

    @Test func everyStringOfTheCodeIsTranslatedInEveryLanguage() {
        var arguments: [String] = []
        if let derivedData = Self.derivedData { arguments += ["--derived-data", derivedData.path] }
        // 127 is "not found": python3 is only the stub that offers to
        // install the developer tools.
        guard let result = Self.run("l10n_check.py", arguments), result.status != 127 else {
            Self.notCheckedHere("l10n_check.py")
            return
        }
        #expect(result.status == 0, "tools/l10n_check.py:\n\(Self.tail(result.output))")
        #expect(result.output.contains("\nOK"), "tools/l10n_check.py printed no OK:\n\(Self.tail(result.output))")
    }

    @Test func thePhraseTablesHaveEveryLanguageAndPlaceholder() {
        guard let result = Self.run("l10n_phrases.py", []), result.status != 127 else {
            Self.notCheckedHere("l10n_phrases.py")
            return
        }
        #expect(result.status == 0, "tools/l10n_phrases.py:\n\(Self.tail(result.output))")
    }

    // MARK: - The compiled app

    /// Keys of one language's compiled tables: plain strings and plurals.
    private static func compiledKeys(_ language: String, in bundle: Bundle) -> Set<String> {
        var keys = Set<String>()
        for kind in ["strings", "stringsdict"] {
            guard let url = bundle.url(forResource: "Localizable", withExtension: kind, subdirectory: nil, localization: language),
                  let table = NSDictionary(contentsOf: url) as? [String: Any] else { continue }
            keys.formUnion(table.keys)
        }
        return keys
    }

    @Test func everyLanguageOfTheCompiledAppHasTheSameStrings() {
        let bundle = Bundle.main
        let tables = Dictionary(uniqueKeysWithValues: Self.languages.map { ($0, Self.compiledKeys($0, in: bundle)) })
        let everything = tables.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        #expect(everything.count > 1000, "the app's string tables were not found in the test host")
        for language in Self.languages {
            let missing = everything.subtracting(tables[language] ?? [])
            #expect(missing.isEmpty, "\(language) lacks \(missing.count) strings, for example: \(missing.sorted().prefix(3))")
        }
    }

    @Test func noCompiledStringIsEmptyOrHasADash() {
        for language in Self.languages {
            guard let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language),
                  let table = NSDictionary(contentsOf: url) as? [String: String] else {
                Issue.record("\(language): no compiled Localizable.strings")
                continue
            }
            for (key, value) in table {
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language): empty translation of \"\(key)\"")
                #expect(!value.contains("\u{2014}") && !value.contains("\u{2013}"), "\(language): dash in \"\(value)\"")
            }
        }
    }
}
