//
//  DocumentCheckOwnAnswer.swift
//  AIGoodbye
//
//  "Prüfe deine vorherige Antwort ausschließlich anhand des
//  Originaldokuments. Welche Aussagen stimmen und welche widersprechen dem
//  Dokument? Belege deine Prüfung mit Textstellen." right after an answer
//  the app gave itself: the request went to the model, which wrote that
//  the person's name stands under „Schulbildung“ (it is the title line)
//  and that the answer was "korrekt, aber sie enthält zwei Fehler". The
//  answer had been about „es dadurch nachweislich“, words of the question
//  the app had taken for a name. Now the app says the answer was its own
//  and holds every passage it quoted, and every entry it listed, against
//  the document: the document's line where it is there, that it is not
//  there where it is not, and a subject that is no name as wrong.
//

import Foundation

nonisolated extension DocumentCheck {

    /// An answer the app gave itself, held against the document passage
    /// by passage.
    struct OwnAnswerCheck {
        /// The document's lines without bullets, and as `normalizedForMatch` gives them.
        let plain: [String]
        let normalized: [String]
        let entries: [DocumentLookup.Entry]
        let headingTitles: [String]
        let firstHeading: Int?
        let own: OwnPhrases
        let more: SectionPhrases
        let sectionPhrases: DocumentSections.Phrases

        init(facts: String, language: AppLanguage, currentYear: Int) {
            plain = facts.components(separatedBy: "\n").map(NameCheck.withoutBullet)
            normalized = plain.map(DocumentFacts.normalizedForMatch)
            entries = DocumentLookup.entries(in: facts, currentYear: currentYear)
            let headings = DocumentFacts.headings(in: facts)
            headingTitles = headings.map(\.title).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            firstHeading = headings.map(\.line).min()
            own = OwnPhrases.for(language)
            more = SectionPhrases.for(language)
            sectionPhrases = DocumentSections.Phrases.for(language)
        }

        /// What the app finds: first the name the answer is about ("Was die
        /// App über „X“ weiß:"), then each quoted passage once and each
        /// listed entry, in the answer's order.
        func findings(in answer: String) -> [Finding] {
            var result: [Finding] = []
            var seen = Set<String>()
            func add(_ finding: Finding?) {
                if let finding, !result.contains(finding) { result.append(finding) }
            }
            if let subject = DocumentCheck.ownSubject(of: answer) {
                seen.insert(DocumentFacts.normalizedForMatch(subject))
                if locate(subject) != nil {
                    add(passage(subject, heading: nil))
                } else if let shorter = nameWithin(subject) {
                    // „Igel-the-Lotti-Rocker nachweislich“: the name and a
                    // word of the question taken with it.
                    add(Finding(right: false, text: fill(own.nameWithExtra, ["quote": subject, "name": shorter])))
                } else if NameCheck.looksLikeName(subject) {
                    add(Finding(right: false, text: fill(own.quotedMissing, ["quote": subject]), neutral: true))
                } else {
                    // „es dadurch nachweislich“: words of the question taken for a name.
                    add(Finding(right: false, text: fill(own.notAName, ["name": subject])))
                }
            }
            // The heading a list stands under: "Im Dokument steht unter „Berufserfahrung“:".
            var listHeading: String?
            for raw in answer.components(separatedBy: "\n") {
                let trimmed = raw.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                let isItem = trimmed.hasPrefix("•")
                let body = isItem ? NameCheck.withoutBullet(trimmed) : trimmed
                let passages = NameCheck.quotedPassages(in: body)
                let headings = passages.filter { headingTitles.contains($0) }
                if !isItem { listHeading = headings.last }
                let heading = headings.last ?? (isItem ? listHeading : nil)
                let texts = passages.filter { !headingTitles.contains($0) }
                if isItem, texts.isEmpty {
                    add(entry(body, heading: heading))
                    continue
                }
                for text in texts where seen.insert(DocumentFacts.normalizedForMatch(text)).inserted {
                    add(passage(text, heading: heading))
                }
            }
            return result
        }

        /// The longest front part of `text`, shorter by whole words, that the
        /// document has.
        func nameWithin(_ text: String) -> String? {
            var words = text.split(separator: " ").map(String.init)
            while words.count > 1 {
                words.removeLast()
                let candidate = words.joined(separator: " ")
                if locate(candidate) != nil { return candidate }
            }
            return nil
        }

        /// A quoted passage: where the document has it, or that it does not.
        private func passage(_ text: String, heading: String?) -> Finding {
            guard let found = locate(text) else {
                return Finding(right: false, text: fill(own.quotedMissing, ["quote": text]), neutral: true)
            }
            if let heading, let wrong = misplaced(text, lines: found.lines, heading: heading) { return wrong }
            return found.whole
                ? Finding(right: true, text: fill(own.quotedFoundWhole, ["quote": text]))
                : Finding(right: true, text: fill(own.quotedFound, ["quote": text, "line": found.text]))
        }

        /// A listed entry as `DocumentLookup` and `DocumentSections` write
        /// one ("1998 bis 2002: Restaurant Igel-the-Lotti-Rocker, Lindau",
        /// perhaps with "(unter „Berufserfahrung“)"), with the document's
        /// line of it; nil when the app cannot tell which line it is.
        private func entry(_ body: String, heading: String?) -> Finding? {
            var text = body
            if text.hasSuffix(")"), let open = text.range(of: " (", options: .backwards),
               NameCheck.quotedPassages(in: String(text[open.upperBound...])).contains(where: { headingTitles.contains($0) }) {
                text = String(text[..<open.lowerBound])
            }
            var period: String?
            var words = text
            if let colon = text.range(of: ": "), text[..<colon.lowerBound].contains(where: \.isNumber) {
                period = String(text[..<colon.lowerBound])
                words = String(text[colon.upperBound...])
            }
            let wanted = " " + DocumentFacts.normalizedForMatch(words) + " "
            guard wanted.count > 3 else { return nil }
            for index in normalized.indices where (" " + normalized[index] + " ").contains(wanted) {
                let owner = entries.first { $0.lines.contains(index) }
                if let period {
                    let typed = DocumentFacts.normalizedForMatch(period)
                    let inLine = (" " + normalized[index] + " ").contains(" " + typed + " ")
                    let ofEntry = owner?.period.map { DocumentFacts.normalizedForMatch($0) == typed } ?? false
                    guard inLine || ofEntry else { continue }
                }
                let lines = owner?.lines ?? [index]
                if let heading, let wrong = misplaced(text, lines: lines, heading: heading) { return wrong }
                let evidence = lines.map { plain[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
                return DocumentFacts.normalizedForMatch(evidence) == DocumentFacts.normalizedForMatch(text)
                    ? Finding(right: true, text: fill(own.quotedFoundWhole, ["quote": text]))
                    : Finding(right: true, text: fill(own.quotedFound, ["quote": text, "line": evidence]))
            }
            return nil
        }

        /// Said to stand under `heading`, it stands under another one, or
        /// in the title line before the first heading.
        private func misplaced(_ text: String, lines: [Int], heading: String) -> Finding? {
            let owner = entries.first { !Set($0.lines).isDisjoint(with: lines) }
            if let under = owner?.heading {
                guard under != heading else { return nil }
                return Finding(right: false, text: fill(more.notUnder, ["name": text, "heading": heading,
                                                                        "headings": sectionPhrases.quoted([under])]))
            }
            guard let firstHeading, lines.allSatisfy({ $0 < firstHeading }) else { return nil }
            return Finding(right: false, text: fill(own.titleNotUnder, ["name": text, "heading": heading]))
        }

        /// The lines of the document that have `text`: one line, else two or
        /// three in a row ("... Igel-the-Lotti-Rocker" and "(fiktiv)"), and
        /// whether they say nothing else.
        func locate(_ text: String) -> (lines: [Int], text: String, whole: Bool)? {
            let wanted = DocumentFacts.normalizedForMatch(text)
            guard wanted.count >= 2 else { return nil }
            for size in 1...3 {
                for start in normalized.indices where start + size <= normalized.count {
                    let window = Array(start..<(start + size)).filter { !normalized[$0].isEmpty }
                    guard window.count == size || size == 1, !window.isEmpty else { continue }
                    let joined = window.map { normalized[$0] }.joined(separator: " ")
                    guard (" " + joined + " ").contains(" " + wanted + " ") else { continue }
                    return (window, window.map { plain[$0] }.joined(separator: " "), joined == wanted)
                }
            }
            return nil
        }

        private func fill(_ template: String, _ values: [String: String]) -> String {
            values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
    }

    /// The name an answer of the app's own is about: "Was die App über
    /// „X“ weiß:" (`NameCheck`), "Im Dokument steht zu „X“:" and "Im
    /// Dokument steht zu „X“ nichts." (`DocumentLookup`), in any app language.
    static func ownSubject(of answer: String) -> String? {
        let templates: [(String, String)] = NameCheck.phrases.values.map { ($0.lead, "{name}") }
            + DocumentAnswers.phrases.values.flatMap { [($0.aboutSubject, "{subject}"), ($0.nothingAbout, "{subject}")] }
        for line in answer.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            for (template, placeholder) in templates {
                let parts = template.components(separatedBy: placeholder)
                guard parts.count == 2, parts[0].count + parts[1].count >= 2,
                      trimmed.count > parts[0].count + parts[1].count,
                      trimmed.hasPrefix(parts[0]), trimmed.hasSuffix(parts[1]) else { continue }
                let subject = String(trimmed.dropFirst(parts[0].count).dropLast(parts[1].count))
                    .trimmingCharacters(in: .whitespaces)
                if !subject.isEmpty { return subject }
            }
        }
        return nil
    }
}
