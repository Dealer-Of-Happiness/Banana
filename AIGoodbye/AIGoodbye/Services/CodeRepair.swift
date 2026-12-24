//
//  CodeRepair.swift
//  AIGoodbye
//
//  Two mistakes in the smallest model's Python that the app can mend
//  without guessing: a standard module used but never imported, and a
//  function written a second time further down.
//
//  Asked for "eine kleine To-do-App mit Hinzufügen, Anzeigen und
//  Löschen", Qwen3.5 0.8B used os and json in 3 programs of 6 without
//  importing them, and once defined the class's methods a second time as
//  one-liners that only call themselves - which in Python replace the
//  real ones, so every call recursed until it crashed. The app adds the
//  imports, drops the second definitions, and says so under the code.
//

import Foundation

nonisolated enum CodeRepair {

    /// `answer` with its Python blocks mended, and a note after the last
    /// one saying what the app changed; unchanged when nothing needed it.
    static func repaired(_ answer: String, language: AppLanguage) -> String {
        guard answer.contains("```") else { return answer }
        var parts = answer.components(separatedBy: "```")
        var imports: [String] = []
        var removed: [String] = []
        var lastChanged: Int?
        for index in stride(from: 1, to: parts.count, by: 2) {
            let block = parts[index]
            guard let newline = block.firstIndex(of: "\n") else { continue }
            let tag = block[..<newline].trimmingCharacters(in: .whitespaces).lowercased()
            guard ["python", "py", "python3"].contains(tag) else { continue }
            let original = String(block[block.index(after: newline)...])
            let deduplicated = withoutRepeatedDefinitions(original)
            let completed = withMissingImports(deduplicated.code)
            guard completed.code != original else { continue }
            parts[index] = String(block[...newline]) + completed.code
            for name in deduplicated.names where !removed.contains(name) { removed.append(name) }
            for module in completed.added where !imports.contains(module) { imports.append(module) }
            lastChanged = index
        }
        guard let last = lastChanged else { return answer }
        // The note goes after the block's closing fence, if it has one.
        if last + 1 < parts.count {
            parts[last + 1] = "\n\n" + note(imports: imports, removed: removed, language: language)
                + (parts[last + 1].hasPrefix("\n") ? "" : "\n") + parts[last + 1]
        }
        return parts.joined(separator: "```")
    }

    // MARK: Definitions written twice

    /// `code` without any `def` or `class` that repeats one already made
    /// in the same place, with its body; and the names dropped. "The same
    /// place" is the whole chain of blocks around it, so a helper defined
    /// inside two different methods, or once under `if` and once under
    /// `else`, is not a repeat. A property's setter is not either.
    static func withoutRepeatedDefinitions(_ code: String) -> (code: String, names: [String]) {
        let lines = code.components(separatedBy: "\n")
        var keep = [Bool](repeating: true, count: lines.count)
        var scopes: [(indent: Int, key: String)] = []
        var seen = Set<String>()
        var names: [String] = []
        var skippingAbove: Int?
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
            if let floor = skippingAbove {
                if trimmed.isEmpty || indent > floor {
                    keep[index] = false
                    continue
                }
                skippingAbove = nil
            }
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            while let top = scopes.last, top.indent >= indent { scopes.removeLast() }
            let opensBlock = trimmed.hasSuffix(":")
            if let name = definedName(trimmed) {
                let key = (scopes.map(\.key) + [name]).joined(separator: "/")
                if seen.contains(key), !isAlternativeDefinition(lines, before: index) {
                    keep[index] = false
                    var above = index - 1
                    while above >= 0, lines[above].trimmingCharacters(in: .whitespaces).hasPrefix("@") {
                        keep[above] = false
                        above -= 1
                    }
                    if !names.contains(name) { names.append(name) }
                    skippingAbove = indent
                    continue
                }
                seen.insert(key)
                scopes.append((indent, name))
            } else if opensBlock {
                // if / else / try / for ...: a scope of its own, by line.
                scopes.append((indent, "#\(index)"))
            }
        }
        guard !names.isEmpty else { return (code, []) }
        let kept = lines.indices.filter { keep[$0] }.map { lines[$0] }
        return (kept.joined(separator: "\n"), names)
    }

    private static func definedName(_ line: String) -> String? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = definition.firstMatch(in: line, range: range),
              let name = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[name])
    }

    private static let definition = try! NSRegularExpression(pattern: #"^(?:async\s+)?(?:def|class)\s+(\w+)\s*[(:]"#)

    /// A setter, deleter or overload: meant to share the name.
    private static func isAlternativeDefinition(_ lines: [String], before index: Int) -> Bool {
        var above = index - 1
        while above >= 0 {
            let trimmed = lines[above].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("@") else { return false }
            if trimmed.contains(".setter") || trimmed.contains(".deleter") || trimmed.contains("overload")
                || trimmed.contains(".register") { return true }
            above -= 1
        }
        return false
    }

    // MARK: Missing imports

    /// `code` with an import for each standard module it uses but does not
    /// import, and the modules added. Only where the use is unmistakable
    /// (`json.dump(`), and never for a name the code defines itself.
    static func withMissingImports(_ code: String) -> (code: String, added: [String]) {
        let known = importedNames(in: code)
        var lines: [String] = []
        var added: [String] = []
        func uses(_ pattern: String) -> Bool {
            code.range(of: pattern, options: .regularExpression) != nil
        }
        for module in modules where !known.contains(module) && !defines(module, in: code) {
            if uses(#"(?<![\w.])"# + module + #"\.[A-Za-z_]"#) {
                lines.append("import \(module)")
                added.append(module)
            }
        }
        if !known.contains("datetime"), !defines("datetime", in: code) {
            if uses(#"(?<![\w.])datetime\.(datetime|date|timedelta|timezone|time)\b"#) {
                lines.append("import datetime")
                added.append("datetime")
            } else if uses(#"(?<![\w.])datetime\.(now|today|utcnow|strptime|fromtimestamp|fromisoformat|combine)\("#) {
                lines.append("from datetime import datetime")
                added.append("datetime")
            }
        }
        if !known.contains("Path"), !defines("Path", in: code), uses(#"(?<![\w.])Path\("#) {
            lines.append("from pathlib import Path")
            added.append("pathlib")
        }
        guard !lines.isEmpty else { return (code, []) }
        // After a "#!" line, if there is one.
        var body = code
        var head = ""
        if body.hasPrefix("#!"), let newline = body.firstIndex(of: "\n") {
            head = String(body[...newline])
            body = String(body[body.index(after: newline)...])
        }
        return (head + lines.joined(separator: "\n") + "\n" + body, added)
    }

    private static let modules = [
        "os", "sys", "json", "re", "random", "math", "time", "csv", "sqlite3", "shutil", "string", "itertools",
        "subprocess", "platform", "uuid", "hashlib", "base64", "pickle", "glob", "copy", "textwrap", "statistics",
        "socket", "threading", "logging", "argparse", "collections", "functools", "tempfile", "calendar",
    ]

    /// Every name an import in `code` brings in, and the modules imported.
    static func importedNames(in code: String) -> Set<String> {
        var names = Set<String>()
        for line in code.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("import ") {
                for item in trimmed.dropFirst(7).split(separator: ",") {
                    let words = item.split(separator: " ").map(String.init)
                    guard let first = words.first else { continue }
                    names.insert(String(first.split(separator: ".").first ?? Substring(first)))
                    if words.count >= 3, words[1] == "as" { names.insert(words[2]) }
                }
            } else if trimmed.hasPrefix("from "), let range = trimmed.range(of: " import ") {
                let module = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5)..<range.lowerBound]
                names.insert(String(module.split(separator: ".").first ?? module))
                let list = trimmed[range.upperBound...].replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
                for item in list.split(separator: ",") {
                    let words = item.split(separator: " ").map(String.init)
                    if let first = words.first { names.insert(first) }
                    if words.count >= 3, words[1] == "as" { names.insert(words[2]) }
                }
            }
        }
        return names
    }

    /// Whether the code makes `name` itself: assigns it, takes it as a
    /// parameter, loops over it, or defines a function or class by it.
    private static func defines(_ name: String, in code: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let patterns = [
            // json = ..., but not json == ...
            #"(?<![\w.])"# + escaped + #"\s*=(?!=)"#,
            // def f(self, json): or def f(json=None)
            #"\bdef\s+\w+\s*\((?:[^)]*,)?\s*\*{0,2}"# + escaped + #"\s*[,)=:]"#,
            // for json in ..., for i, json in ...
            #"\bfor\s+(?:[\w\s,()]*,\s*)?"# + escaped + #"\s*(?:,[\w\s,()]*)?\s+in\b"#,
            #"\bas\s+"# + escaped + #"\b"#,
            #"\b(def|class)\s+"# + escaped + #"\b"#,
        ]
        return patterns.contains { code.range(of: $0, options: .regularExpression) != nil }
    }

    // MARK: Longer programs from the smallest models

    /// A note under a longer program from one of the smallest models, or
    /// nil. Asked for a To-do app, the smallest model wrote programs that
    /// run but do not do what they say: a delete that looks for a key it
    /// never stored, a menu item that claims the tasks are saved, a "reset
    /// menu" that deletes every task and quits. In 24 programs only one
    /// added, showed and deleted correctly. That is not something the app
    /// can mend, so it says so where the program is.
    static func reviewNote(for answer: String, language: AppLanguage) -> String? {
        let program = TurnContext.codeBlocks(in: answer).contains { block in
            let tag = block.tag.lowercased()
            guard !["html", "htm", "css", "xml", "svg", "json", "yaml", "markdown", "md", "text", "txt"].contains(tag) else { return false }
            let lines = block.code.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard lines.count >= 25 else { return false }
            return !tag.isEmpty || block.code.range(of: #"(?m)^\s*(def|class|function|func|import|from|public|int main|#include)\b"#,
                                                    options: .regularExpression) != nil
        }
        guard program else { return nil }
        return "*(" + (reviewNotes[language] ?? reviewNotes[.english]!) + ")*"
    }

    static let reviewNotes: [AppLanguage: String] = [
        .english: "Note from the app: small language models often make logic mistakes in longer programs. Run the code and check it before you rely on it.",
        .german: "Hinweis der App: Kleine Sprachmodelle machen in längeren Programmen oft Logikfehler. Probier den Code aus und prüf ihn, bevor du dich darauf verlässt.",
        .french: "Remarque de l'app : les petits modèles de langage font souvent des erreurs de logique dans les programmes plus longs. Exécute le code et vérifie-le avant de t'y fier.",
        .spanish: "Nota de la app: los modelos de lenguaje pequeños suelen cometer errores de lógica en programas más largos. Ejecuta el código y revísalo antes de fiarte de él.",
        .italian: "Nota dell'app: i modelli linguistici piccoli fanno spesso errori di logica nei programmi più lunghi. Prova il codice e controllalo prima di fidarti.",
        .portuguese: "Nota do app: modelos de linguagem pequenos costumam cometer erros de lógica em programas mais longos. Rode o código e confira antes de confiar nele.",
        .russian: "Примечание приложения: маленькие языковые модели часто допускают логические ошибки в длинных программах. Запусти код и проверь его, прежде чем на него полагаться.",
        .ukrainian: "Примітка застосунку: малі мовні моделі часто роблять логічні помилки в довших програмах. Запусти код і перевір його, перш ніж на нього покладатися.",
        .greek: "Σημείωση της εφαρμογής: τα μικρά γλωσσικά μοντέλα κάνουν συχνά λογικά λάθη σε μεγαλύτερα προγράμματα. Τρέξε τον κώδικα και έλεγξέ τον πριν βασιστείς σε αυτόν.",
        .japanese: "アプリからの注意：小さな言語モデルは、長めのプログラムで論理的な誤りをよく含みます。頼る前に、実行して確認してください。",
        .korean: "앱 안내: 작은 언어 모델은 긴 프로그램에서 논리 오류를 자주 냅니다. 믿고 쓰기 전에 코드를 실행해 확인해 보세요.",
        .mandarin: "应用提示：小型语言模型在较长的程序中经常出现逻辑错误。请先运行并检查代码，再依赖它。",
        .traditionalChinese: "App 的提醒：小型語言模型在比較長的程式裡常常出現邏輯錯誤。請先執行並檢查程式碼，再放心使用。",
        .cantonese: "App 提示：細型語言模型喺較長嘅程式入面成日有邏輯錯誤。用之前請先運行同檢查一下段代碼。",
    ]

    // MARK: The note

    static func note(imports: [String], removed: [String], language: AppLanguage) -> String {
        let p = notes[language] ?? notes[.english]!
        let template: String
        switch (imports.isEmpty, removed.isEmpty) {
        case (false, true): template = p.imports
        case (true, false): template = p.removed
        default: template = p.both
        }
        return "*(" + template.replacingOccurrences(of: "{imports}", with: imports.joined(separator: ", "))
            .replacingOccurrences(of: "{names}", with: removed.joined(separator: ", ")) + ")*"
    }

    static let notes: [AppLanguage: (imports: String, removed: String, both: String)] = [
        .english: ("The app added missing imports: {imports}.",
                   "The app removed functions that were written twice: {names}.",
                   "The app added missing imports ({imports}) and removed functions that were written twice ({names})."),
        .german: ("Die App hat fehlende Importe ergänzt: {imports}.",
                  "Die App hat doppelt geschriebene Funktionen entfernt: {names}.",
                  "Die App hat fehlende Importe ergänzt ({imports}) und doppelt geschriebene Funktionen entfernt ({names})."),
        .french: ("L'app a ajouté des imports manquants : {imports}.",
                  "L'app a supprimé des fonctions écrites deux fois : {names}.",
                  "L'app a ajouté des imports manquants ({imports}) et supprimé des fonctions écrites deux fois ({names})."),
        .spanish: ("La app añadió importaciones que faltaban: {imports}.",
                   "La app eliminó funciones escritas dos veces: {names}.",
                   "La app añadió importaciones que faltaban ({imports}) y eliminó funciones escritas dos veces ({names})."),
        .italian: ("L'app ha aggiunto gli import mancanti: {imports}.",
                   "L'app ha rimosso funzioni scritte due volte: {names}.",
                   "L'app ha aggiunto gli import mancanti ({imports}) e rimosso funzioni scritte due volte ({names})."),
        .portuguese: ("O app adicionou imports que faltavam: {imports}.",
                      "O app removeu funções escritas duas vezes: {names}.",
                      "O app adicionou imports que faltavam ({imports}) e removeu funções escritas duas vezes ({names})."),
        .russian: ("Приложение добавило недостающие импорты: {imports}.",
                   "Приложение удалило функции, написанные дважды: {names}.",
                   "Приложение добавило недостающие импорты ({imports}) и удалило функции, написанные дважды ({names})."),
        .ukrainian: ("Застосунок додав відсутні імпорти: {imports}.",
                     "Застосунок видалив функції, написані двічі: {names}.",
                     "Застосунок додав відсутні імпорти ({imports}) і видалив функції, написані двічі ({names})."),
        .greek: ("Η εφαρμογή πρόσθεσε εισαγωγές που έλειπαν: {imports}.",
                 "Η εφαρμογή αφαίρεσε συναρτήσεις που είχαν γραφτεί δύο φορές: {names}.",
                 "Η εφαρμογή πρόσθεσε εισαγωγές που έλειπαν ({imports}) και αφαίρεσε συναρτήσεις που είχαν γραφτεί δύο φορές ({names})."),
        .japanese: ("アプリが不足していたインポートを追加しました：{imports}。",
                    "アプリが二重に書かれた関数を削除しました：{names}。",
                    "アプリが不足していたインポート（{imports}）を追加し、二重に書かれた関数（{names}）を削除しました。"),
        .korean: ("앱이 빠진 import를 추가했습니다: {imports}.",
                  "앱이 두 번 작성된 함수를 삭제했습니다: {names}.",
                  "앱이 빠진 import({imports})를 추가하고 두 번 작성된 함수({names})를 삭제했습니다."),
        .mandarin: ("应用补上了缺少的导入：{imports}。",
                    "应用删除了重复编写的函数：{names}。",
                    "应用补上了缺少的导入（{imports}），并删除了重复编写的函数（{names}）。"),
        .traditionalChinese: ("App 補上了缺少的匯入：{imports}。",
                    "App 刪除了重複寫了兩次的函式：{names}。",
                    "App 補上了缺少的匯入（{imports}），並刪除了重複寫了兩次的函式（{names}）。"),
        .cantonese: ("App 補返咗漏咗嘅匯入：{imports}。",
                     "App 刪除咗寫咗兩次嘅函數：{names}。",
                     "App 補返咗漏咗嘅匯入（{imports}），亦刪除咗寫咗兩次嘅函數（{names}）。"),
    ]
}
