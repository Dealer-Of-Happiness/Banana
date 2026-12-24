//
//  Places.swift
//  AIGoodbye
//
//  Which continent a place is on, answered and checked by the app itself.
//
//  Asked "Auf welchem Kontinent liegt Mallorca? Antworte nur mit dem
//  Kontinent.", the smallest model answered "Mallorca liegt im
//  Südamerika." Later, summarizing a document, it wrote "Kontinent:
//  Südamerika (Mallorca)" and called that correct. The continent of a
//  country, a big island or a big city does not change, so the app answers
//  that question from its own table (`PlacesData`), and marks a sentence
//  in an answer that puts a place from the table on a continent it is not
//  on.
//
//  Both stay quiet when unsure: a question that asks for more than that,
//  a sentence that names two places or two continents, says "nicht", or
//  only mentions a place and a continent in passing ("Sushi aus Japan ist
//  in Europa beliebt") is left alone.
//

import Foundation

nonisolated enum Places {

    // MARK: - The question

    /// The app's own answer to "Auf welchem Kontinent liegt Mallorca?",
    /// "In welchem Land liegt Sizilien?" ("Sizilien liegt in Italien
    /// (Europa)."), "Wo liegt Emmerich am Rhein?", "In welchem Bundesland
    /// liegt Bocholt?", "Ist Emmerich am Rhein nicht in Nordrhein
    /// Westfalen?", "What continent is Kenya in?", in the 13 app languages;
    /// nil when the question is not one of these or names no place in the
    /// table.
    ///
    /// `knownNames` is the user's word list. Asked for the continent of a
    /// name from it, or of a stage name like "Igel-the-Lotti-Rocker", the
    /// smallest model copied the app's answer from the turn before ("...
    /// liegt in Deutschland (Deutschland)."); the app says it is a name, not
    /// a place it knows.
    static func answer(for question: String, language: AppLanguage, knownNames: [String] = []) -> String? {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 300 else { return nil }
        // Typed all in lower case ("what continent is kenya in"), names count
        // in lower case too; otherwise only with a capital, so "the island"
        // in an English question is not Iceland ("Island" in German).
        let strict = hasInnerCapital(text)
        var asked: Asked?
        var only = Only()
        for range in sentences(in: text) {
            let scan = Scan(String(text[range]), strict: strict)
            let folded = String(scan.folded)
            if matches(Patterns.onlyContinent, folded) { only.continent = true }
            if matches(Patterns.onlyCountry, folded) { only.country = true }
            if matches(Patterns.onlyRegion, folded) { only.region = true }
            if let kind = questionKind(folded) {
                // One question to a message.
                guard asked == nil, let subject = askedSubject(in: scan, knownNames: knownNames) else { return nil }
                asked = Asked(kind: kind, subject: subject)
            } else if let yesNo = yesNoQuestion(in: scan, knownNames: knownNames) {
                guard asked == nil else { return nil }
                asked = yesNo
            } else if !isInstruction(folded) {
                // "Und wie ist das Wetter dort?": more is asked than the app knows.
                return nil
            }
        }
        guard let asked else { return nil }
        return reply(to: asked, only: only, language: language)
    }

    /// "Antworte nur mit dem Kontinent.", "Bitte kurz.", "Danke!".
    static func isInstruction(_ folded: String) -> Bool {
        guard folded.count <= 120 else { return false }
        var rest = folded
        for pattern in [Patterns.onlyContinent, Patterns.onlyCountry, Patterns.onlyRegion] {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return onlyFillers(rest)
    }

    static func onlyFillers(_ text: String) -> Bool {
        let words = text.components(separatedBy: CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters).union(.symbols))
        return words.allSatisfy { word in
            word.isEmpty || matches(Patterns.fillerWords, word) || matches(Patterns.fillerRun, word)
        }
    }

    /// Whether `text` has a capital letter other than at the start of a
    /// sentence.
    static func hasInnerCapital(_ text: String) -> Bool {
        var atStart = true
        for character in text {
            if character.isLetter {
                if character.isUppercase, !atStart { return true }
                atStart = false
            } else if ".!?。！？\n".contains(character) {
                atStart = true
            }
        }
        return false
    }

    // MARK: - Claims in an answer

    /// A one-sentence correction for a sentence that puts a known place on
    /// the wrong continent ("Mallorca liegt im Südamerika." -> "Mallorca
    /// liegt in Europa, nicht in Südamerika.") or a town in the wrong Land
    /// ("Emmerich liegt im Bundesland Baden-Württemberg." -> "Emmerich am
    /// Rhein liegt in Nordrhein-Westfalen, nicht in Baden-Württemberg."),
    /// nil if nothing is wrong or nothing checkable.
    static func correction(in sentence: String, language: AppLanguage) -> String? {
        var previous: [Int] = []
        for range in sentences(in: sentence) {
            // A model writes names with capitals; "turkey", "china" and
            // "island" in lower case are other words.
            let scan = Scan(String(sentence[range]), strict: true)
            if let claim = wrongClaim(in: scan) {
                let phrases = Phrases.for(language)
                return phrases.fill(phrases.correction, place: claim.place.name(language), areas: claim.place.areas,
                                    wrong: claim.said)
            }
            if let claim = regionClaim(in: scan, previous: previous) {
                return regionCorrection(claim, language: language)
            }
            previous = checkableTowns(in: scan)
        }
        return nil
    }

    /// The answer with each wrong continent or Land marked right after the
    /// sentence or line: "Mallorca liegt im Südamerika." -> "Mallorca liegt
    /// im Südamerika. *(Mallorca liegt in Europa.)*". Lines inside ``` code
    /// blocks stay as they are. Unchanged when nothing is wrong.
    static func marked(_ answer: String, language: AppLanguage) -> String {
        var lines = answer.components(separatedBy: "\n")
        var inCode = false
        var changed = false
        // The towns of the sentence before, for "Es gehört nicht zu ...".
        var previous: [Int] = []
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                previous = []
                continue
            }
            guard !inCode, !trimmed.isEmpty else { continue }
            let line = markedLine(lines[index], language: language, previous: &previous)
            if line != lines[index] {
                lines[index] = line
                changed = true
            }
        }
        return changed ? lines.joined(separator: "\n") : answer
    }

    private static func markedLine(_ line: String, language: AppLanguage, previous: inout [Int]) -> String {
        let phrases = Phrases.for(language)
        var notes: [(offset: Int, text: String)] = []
        for range in sentences(in: line) {
            let scan = Scan(String(line[range]), strict: true)
            let text: String
            if let claim = wrongClaim(in: scan) {
                text = phrases.fill(phrases.mark, place: claim.place.name(language), areas: claim.place.areas)
            } else if let claim = regionClaim(in: scan, previous: previous) {
                text = regionMark(claim, language: language)
            } else {
                previous = checkableTowns(in: scan)
                continue
            }
            previous = checkableTowns(in: scan)
            let note = " *(" + text + ")*"
            // Marked before: the answer went through here once already.
            if line[range.upperBound...].hasPrefix(note) { continue }
            notes.append((line.distance(from: line.startIndex, to: range.upperBound), note))
        }
        var result = line
        // From the end, so earlier offsets stay valid.
        for note in notes.reversed() {
            result.insert(contentsOf: note.text, at: result.index(result.startIndex, offsetBy: note.offset))
        }
        return result
    }

    struct Claim {
        let place: Place
        let said: Area
    }

    /// The place and the continent of a sentence that puts the place on a
    /// continent it is not on; nil for anything else.
    static func wrongClaim(in sentence: String) -> Claim? {
        wrongClaim(in: Scan(sentence, strict: true))
    }

    static func wrongClaim(in scan: Scan) -> Claim? {
        guard scan.original.count <= 400 else { return nil }
        var places: [(mention: Mention, id: Int)] = []
        var areas: [(mention: Mention, area: Area)] = []
        for mention in scan.mentions {
            switch mention.kind {
            case .blocker: return nil
            case .place(let id): places.append((mention, id))
            case .area(let area): areas.append((mention, area))
            }
        }
        // "Mallorca liegt in Australien": the country's name for the continent.
        if areas.isEmpty, places.count == 2, let australia = table.byCode["AU"],
           let index = places.firstIndex(where: { $0.id == australia }), places[1 - index].id != australia {
            areas = [(places[index].mention, .australia)]
            places.remove(at: index)
        }
        guard places.count == 1, areas.count == 1 else { return nil }
        let place = table.places[places[0].id]
        let area = areas[0]
        // "Achim ist in Asien" is about a man, not the town.
        guard !table.words.contains(Array(scan.folded[places[0].mention.folded])),
              place.accepted.isDisjoint(with: area.area.covers),
              !scan.touchesHyphen(area.mention) else { return nil }
        let skeleton = scan.skeleton(place: places[0].mention, area: area.mention)
        guard !matches(Patterns.negation, skeleton), matches(Patterns.claim, skeleton) else { return nil }
        return Claim(place: place, said: area.area)
    }

    // MARK: - Sentences

    /// The sentences of `text`, each with its full stop and any closing
    /// marks right after it (".**", ".)").
    static func sentences(in text: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        var index = text.startIndex
        func add(_ end: String.Index) {
            var low = start
            var high = end
            while low < high, text[low].isWhitespace { low = text.index(after: low) }
            while high > low, text[text.index(before: high)].isWhitespace { high = text.index(before: high) }
            if low < high { result.append(low..<high) }
        }
        while index < text.endIndex {
            let character = text[index]
            let hard = "?!？！。\n".contains(character)
            if hard || (character == "." && isFullStop(in: text, at: index)) {
                var end = text.index(after: index)
                while end < text.endIndex, "?!？！。.)]}\"'”’»」』*_".contains(text[end]) {
                    end = text.index(after: end)
                }
                add(end)
                start = end
                index = end
            } else {
                index = text.index(after: index)
            }
        }
        add(text.endIndex)
        return result
    }

    /// A full stop, not the dot of "U.S.A.", "z.B.", "St." or "1.".
    private static func isFullStop(in text: String, at index: String.Index) -> Bool {
        var after = text.index(after: index)
        while after < text.endIndex, ")]}\"'”’»」』*_".contains(text[after]) { after = text.index(after: after) }
        guard after == text.endIndex || text[after].isWhitespace else { return false }
        var wordStart = index
        while wordStart > text.startIndex {
            let previous = text.index(before: wordStart)
            guard text[previous].isLetter || text[previous].isNumber else { break }
            wordStart = previous
        }
        let word = text[wordStart..<index]
        if word.isEmpty { return true }
        if word.count == 1, word.first?.isLetter == true { return false }
        if word.allSatisfy(\.isNumber) {
            // "1. Mallorca ..." at the start of a line is a list number.
            let before = text[text.startIndex..<wordStart]
            return !before.allSatisfy(\.isWhitespace)
        }
        return !abbreviations.contains(word.lowercased())
    }

    private static let abbreviations: Set<String> = [
        "st", "dr", "mr", "mrs", "ms", "nr", "ca", "bzw", "vgl", "prof", "sr", "jr", "mt", "ft", "inc", "ltd",
        "co", "evtl", "ggf", "inkl", "sog", "jh",
        // In town names: "Hann. Münden", "Halle (Westf.)", "Adorf/Vogtl.".
        "hann", "westf", "vogtl", "erzgeb", "rhld", "sa",
    ]

    // MARK: - Finding names

    /// A name found in a text: where it is in the folded text and in the
    /// original characters.
    struct Mention {
        enum Kind: Equatable {
            case place(Int)
            case area(Area)
            case blocker
        }
        let kind: Kind
        let folded: Range<Int>
        let original: Range<Int>
    }

    /// A text, folded for matching, with the names found in it. Longer
    /// names win over the shorter names inside them: "South Africa" is a
    /// country, not a continent; "Südamerika" a continent, not "Amerika".
    struct Scan {
        let original: [Character]
        let folded: [Character]
        /// For each folded character, the original character it came from.
        let origin: [Int]
        let mentions: [Mention]

        init(_ text: String, strict: Bool) {
            let original = Array(text)
            var folded: [Character] = []
            var origin: [Int] = []
            folded.reserveCapacity(original.count)
            for (index, character) in original.enumerated() {
                for part in Places.fold(character) {
                    folded.append(part)
                    origin.append(index)
                }
            }
            var found: [Mention] = []
            let index = Places.table.index
            for start in folded.indices {
                guard let entries = index[folded[start]] else { continue }
                // Inside a word no name starts (`startsWell`); with 2,262
                // towns in the table, this skips most of the work.
                if start > 0, Places.script(of: folded[start]) == .alphabetic,
                   Places.isAlphanumeric(folded[start - 1]) { continue }
                for entry in entries {
                    let end = start + entry.chars.count
                    guard end <= folded.count,
                          Places.startsWell(entry, before: start > 0 ? folded[start - 1] : nil) else { continue }
                    var same = true
                    for offset in 1..<entry.chars.count where folded[start + offset] != entry.chars[offset] {
                        same = false
                        break
                    }
                    guard same, Places.endsWell(entry, in: folded, at: end) else { continue }
                    let span = origin[start]..<(origin[end - 1] + 1)
                    if let exact = entry.exact, String(original[span]) != exact { continue }
                    let first = original[span.lowerBound]
                    if first.isLowercase, strict || entry.common { continue }
                    found.append(Mention(kind: entry.kind, folded: start..<end, original: span))
                }
            }
            found.sort {
                $0.folded.count != $1.folded.count
                    ? $0.folded.count > $1.folded.count : $0.folded.lowerBound < $1.folded.lowerBound
            }
            var taken = [Bool](repeating: false, count: folded.count)
            var kept: [Mention] = []
            for mention in found where !mention.folded.contains(where: { taken[$0] }) {
                kept.append(mention)
                for position in mention.folded { taken[position] = true }
            }
            self.original = original
            self.folded = folded
            self.origin = origin
            self.mentions = kept.sorted { $0.folded.lowerBound < $1.folded.lowerBound }
        }

        /// "Europa-Park", "Asien-Pazifik": a continent's name inside
        /// another name.
        func touchesHyphen(_ mention: Mention) -> Bool {
            let hyphens: Set<Character> = ["-", "\u{2010}", "\u{2011}"]
            if mention.original.lowerBound > 0, hyphens.contains(original[mention.original.lowerBound - 1]) { return true }
            if mention.original.upperBound < original.count, hyphens.contains(original[mention.original.upperBound]) {
                return true
            }
            return false
        }

        /// The folded sentence with PLACE and CONT for the two names,
        /// without Markdown and list marks: "kontinent: CONT (PLACE)".
        func skeleton(place: Mention, area: Mention) -> String {
            skeleton(marks: [(place.folded, "\u{E000}"), (area.folded, "\u{E001}")])
        }

        /// The same with any names replaced by their marks.
        func skeleton(marks: [(Range<Int>, Character)]) -> String {
            var chars: [Character] = []
            var position = 0
            while position < folded.count {
                if let mark = marks.first(where: { $0.0.lowerBound == position }) {
                    chars.append(mark.1)
                    position = mark.0.upperBound
                } else {
                    if !"*_`~".contains(folded[position]) { chars.append(folded[position]) }
                    position += 1
                }
            }
            var text = String(chars)
            for (pattern, replacement) in [
                (#"\s+"#, " "),
                (#"^ ?(?:(?:#+|>+|[-+•·▪◦‣]|\d+[.)]) )+"#, ""),
                (#"^[ "'„“”«»「『]+|[ "'„“”«»」』\s.!。！…\p{So}\p{Sk}]+$"#, ""),
                // A sentence in brackets as a whole.
                (#"^\((.*)\)$"#, "$1"),
                (#"[ .!。！…]+$"#, ""),
            ] {
                text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
            }
            return text
        }
    }

    /// Whether a name may start after `before`: not inside a word, and for
    /// Japanese not inside a longer katakana word (ニューギニア is not
    /// ギニア).
    fileprivate static func startsWell(_ entry: Entry, before: Character?) -> Bool {
        guard let before else { return true }
        switch script(of: entry.chars[0]) {
        case .alphabetic: return !isAlphanumeric(before)
        case .hangul: return !isAlphanumeric(before) && script(of: before) != .hangul
        case .kana: return script(of: before) != .kana
        case .han: return true
        }
    }

    /// Whether a name may end before `end`: not inside a word; in Korean
    /// only an ending may follow ("마요르카는"), in Chinese and Japanese no
    /// character that makes it something else (日本語).
    fileprivate static func endsWell(_ entry: Entry, in folded: [Character], at end: Int) -> Bool {
        guard end < folded.count, let last = entry.chars.last else { return true }
        let next = folded[end]
        switch script(of: last) {
        case .alphabetic:
            return !isAlphanumeric(next)
        case .hangul:
            guard script(of: next) == .hangul else { return !isAlphanumeric(next) }
            var run = ""
            var position = end
            while position < folded.count, script(of: folded[position]) == .hangul {
                run.append(folded[position])
                position += 1
            }
            return koreanParticles.contains(run)
        case .kana:
            return script(of: next) != .kana && !hanSuffixes.contains(next)
        case .han:
            return !hanSuffixes.contains(next)
        }
    }

    /// Katakana words run together (ニューギニア), so a katakana name has
    /// to start and end at a change of script; hiragana is the grammar
    /// around names (ケニアは) and counts with the Chinese characters.
    private enum Script {
        case alphabetic, hangul, kana, han
    }

    private static func script(of character: Character) -> Script {
        guard let value = character.unicodeScalars.first?.value else { return .alphabetic }
        switch value {
        case 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return .kana
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: return .hangul
        case 0x3040...0x309F, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FFFF: return .han
        default: return .alphabetic
        }
    }

    static func isAlphanumeric(_ character: Character) -> Bool {
        if character.isNumber { return true }
        return character.isLetter && script(of: character) == .alphabetic
    }

    /// Lower case, and Latin and Greek letters without accents. Kana keep
    /// their marks (が is not か) and Cyrillic its letters (й is not и);
    /// only ё, written both ways, becomes е.
    static func fold(_ character: Character) -> [Character] {
        if let ascii = character.asciiValue {
            if (65...90).contains(ascii) { return [Character(Unicode.Scalar(ascii + 32))] }
            return character == "`" ? ["'"] : [character]
        }
        switch character {
        case "\u{2019}", "\u{2018}", "\u{02BC}", "\u{00B4}": return ["'"]
        case "\u{00A0}", "\u{202F}", "\u{2009}", "\u{3000}": return [" "]
        case "\u{2010}", "\u{2011}": return ["-"]
        case "ς": return ["σ"]
        case "ё", "Ё": return ["е"]
        default: break
        }
        let lower = String(character).lowercased()
        guard let value = character.unicodeScalars.first?.value, value < 0x0400 else { return Array(lower) }
        return Array(lower.folding(options: .diacriticInsensitive, locale: nil))
    }

    static func folded(_ text: String) -> [Character] {
        text.flatMap { fold($0) }
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// A sentence the app wrote, ready to show: Korean endings chosen for
    /// the word before them, the first letter a capital ("Die Azoren").
    static func finished(_ text: String) -> String {
        var result = text
        for (token, afterConsonant, afterVowel) in [("{은는}", "은", "는"), ("{이가}", "이", "가"), ("{과와}", "과", "와")] {
            while let range = result.range(of: token) {
                let value = result[..<range.lowerBound].last?.unicodeScalars.first?.value ?? 0
                let ending: String
                if (0xAC00...0xD7A3).contains(value) {
                    ending = (value - 0xAC00) % 28 == 0 ? afterVowel : afterConsonant
                } else {
                    ending = afterConsonant + "(" + afterVowel + ")"
                }
                result.replaceSubrange(range, with: ending)
            }
        }
        guard let first = result.first else { return result }
        return first.uppercased() + result.dropFirst()
    }

    /// A country's name without an article: "Vereinigte Staaten".
    static func countryName(_ code: String, language: AppLanguage) -> String {
        guard let id = table.byCode[code] else { return code }
        let place = table.places[id]
        return place.bare[language] ?? place.bare[.english] ?? code
    }

    // MARK: - The table

    /// One name to look for.
    struct Entry: Sendable {
        let chars: [Character]
        let kind: Mention.Kind
        /// Also an ordinary word: needs a capital even in a lower-case message.
        let common: Bool
        /// Only as written: "US", "UK" ("us" is a word).
        let exact: String?
    }

    struct Table: Sendable {
        let places: [Place]
        let byCode: [String: Int]
        /// The Länder by code ("DE-NW").
        let regions: [String: Int]
        /// For a town's name as a text writes it, folded, the Länder with
        /// another municipality of that name (`townHomonyms`).
        let homonyms: [[Character]: Set<String>]
        /// Town names that are also ordinary words or first names, folded
        /// (`townWords`): never checked in an answer.
        let words: Set<[Character]>
        /// Names by their first folded character.
        let index: [Character: [Entry]]
    }

    static let table = buildTable()

    static var appLanguages: [AppLanguage] { AppLanguage.allCases.filter { $0 != .automatic } }

    private static func buildTable() -> Table {
        var places: [Place] = []
        var byCode: [String: Int] = [:]
        var namesOf: [[String]] = []

        // Countries, named by Foundation in every app language.
        let subjects = countrySubjects.mapValues { line -> [String: String] in
            var result: [String: String] = [:]
            for pair in line.components(separatedBy: ",") {
                let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if parts.count == 2 { result[parts[0]] = parts[1] }
            }
            return result
        }
        for code in countryAreas.keys.sorted() {
            var names: [AppLanguage: Name] = [:]
            var bare: [AppLanguage: String] = [:]
            var match: [String] = []
            for language in appLanguages {
                let foundation = Locale(identifier: language.rawValue).localizedString(forRegionCode: code)
                if let foundation { match.append(contentsOf: variants(of: foundation)) }
                guard let display = countryDisplay[code]?[language] ?? foundation.map(cleaned) else { continue }
                bare[language] = display
                match.append(display)
                if let subject = subjects[language]?[code] {
                    let parsed = parse(subject)
                    names[language] = parsed.name
                    match.append(parsed.match)
                } else {
                    names[language] = Name(text: display, plural: false)
                }
            }
            // Chinese is written more than one way: Kenya is 肯尼亚 in the
            // mainland's writing and 肯亞 in Taiwan's, and a question in
            // Cantonese may use either. Asked 肯亞喺邊個洲？, the table
            // knew only the first.
            for identifier in ["zh-Hans", "zh-Hant", "zh-Hant-TW", "zh-Hant-HK"] {
                if let name = Locale(identifier: identifier).localizedString(forRegionCode: code) {
                    match.append(contentsOf: variants(of: name))
                }
            }
            match += list(countryAliases[code] ?? "")
            let areas = countryAreas[code] ?? []
            byCode[code] = places.count
            places.append(Place(id: code, country: nil, areas: areas,
                                accepted: Set(areas).union(countryAlso[code] ?? []), names: names, bare: bare))
            namesOf.append(match)
        }

        // The Länder, and the towns in them by official name. A name of two
        // towns in two Länder ("Lichtenau") is neither.
        var regionsByName: [String: RegionInfo] = [:]
        for info in regionInfos {
            regionsByName[parse(info.names.components(separatedBy: "|")[0]).match] = info
        }
        var townRegions: [String: Set<String>] = [:]
        for (code, names) in townLists {
            for name in names.components(separatedBy: "|") { townRegions[name, default: []].insert(code) }
        }
        var regions: [String: Int] = [:]
        // German names that are a place already: Berlin, München.
        var taken = Set<String>()

        // Islands, regions and cities.
        for spot in spots + townSpots {
            let fields = spot.names.components(separatedBy: "|")
            guard fields.count == fieldOrder.count else { continue }
            var names: [AppLanguage: Name] = [:]
            var match: [String] = []
            for (language, field) in zip(fieldOrder, fields) {
                var text = field.isEmpty ? fields[0] : field
                let shownOnly = text.hasPrefix("~")
                if shownOnly { text.removeFirst() }
                let parsed = parse(text)
                names[language] = parsed.name
                if !shownOnly { match.append(parsed.match) }
            }
            // Taiwan's name where it has one of its own, Hong Kong's
            // otherwise: the two write most places alike.
            names[.traditionalChinese] = names[.cantonese]
            if let taiwan = taiwanNames[fields[0]] {
                let parsed = parse(taiwan)
                names[.traditionalChinese] = parsed.name
                match.append(parsed.match)
            }
            match += list(spot.also)
            let countryAreasHere = spot.country.flatMap { code in byCode[code].map { places[$0] } }
            let areas = spot.areas ?? countryAreasHere?.areas ?? []
            let accepted = spot.areas.map { Set($0) } ?? countryAreasHere?.accepted ?? Set(areas)
            // Berlin and Wien are cities and Länder; München is in Bayern.
            let german = parse(fields[0]).match
            var region: String?
            var isRegion = false
            if let info = regionsByName[german], info.country == spot.country {
                region = info.code
                isRegion = true
                regions[info.code] = places.count
                match += regionNames(info)
            } else if let codes = townRegions[german], codes.count == 1, let code = codes.first,
                      code.hasPrefix((spot.country ?? "") + "-") {
                region = code
            }
            if region != nil { taken.insert(german) }
            places.append(Place(id: fields[0], country: spot.country, areas: areas,
                                accepted: accepted.union(spot.accept), names: names, bare: [:],
                                region: region, isRegion: isRegion))
            namesOf.append(match)
        }

        // The other Länder.
        for info in regionInfos where regions[info.code] == nil {
            let fields = info.names.components(separatedBy: "|")
            guard fields.count == fieldOrder.count, let countryID = byCode[info.country] else { continue }
            var names: [AppLanguage: Name] = [:]
            var bare: [AppLanguage: String] = [:]
            for (language, field) in zip(fieldOrder, fields) {
                let parsed = parse(field.isEmpty ? fields[0] : field)
                names[language] = parsed.name
                bare[language] = parsed.match
            }
            names[.traditionalChinese] = names[.cantonese]
            bare[.traditionalChinese] = bare[.cantonese]
            if let taiwan = taiwanNames[fields[0]] {
                let parsed = parse(taiwan)
                names[.traditionalChinese] = parsed.name
                bare[.traditionalChinese] = parsed.match
            }
            let german = parse(fields[0]).match
            regions[info.code] = places.count
            taken.insert(german)
            places.append(Place(id: german, country: info.country, areas: places[countryID].areas,
                                accepted: places[countryID].accepted, names: names, bare: bare,
                                region: info.code, isRegion: true))
            namesOf.append(regionNames(info))
        }

        // The towns, by their official names and the ways to write them
        // ("Emmerich am Rhein", "Sankt Ingbert", "Muenster"); their short
        // forms ("Emmerich") only where no other place has them.
        var shortNamesOf: [Int: [String]] = [:]
        for (code, names) in townLists {
            guard let countryID = byCode[String(code.prefix(2))] else { continue }
            for name in names.components(separatedBy: "|") {
                guard !taken.contains(name), townRegions[name]?.count == 1, !townsLeftOut.contains(name) else { continue }
                var strong = townVariants(of: name)
                if let alias = townAliases[name] { strong += townVariants(of: alias) }
                if let short = shortTownName(name), !townsLeftOut.contains(short) {
                    shortNamesOf[places.count] = townVariants(of: short)
                }
                places.append(Place(id: name, country: String(code.prefix(2)), areas: places[countryID].areas,
                                    accepted: places[countryID].accepted,
                                    names: [.german: Name(text: name, plural: false)], bare: [:],
                                    region: code, isTown: true))
                namesOf.append(strong)
            }
        }

        // Continents and blocked names take their words first.
        var entries: [Entry] = []
        var reserved = Set<[Character]>()
        for (area, words) in areaWords {
            for word in list(words) {
                let chars = folded(word)
                reserved.insert(chars)
                entries.append(Entry(chars: chars, kind: .area(area), common: false, exact: nil))
            }
        }
        for word in list(blockerWords) + list(regionBlockers) {
            let chars = folded(word)
            reserved.insert(chars)
            entries.append(Entry(chars: chars, kind: .blocker, common: false, exact: nil))
        }

        // A name of two places counts for the country ("Mexico" is the
        // country in English and the city in French) or, between two of
        // the same kind, for neither.
        let excluded = Set(excludedNames.map(folded))
        var owners: [[Character]: Set<Int>] = [:]
        var written: [[Character]: String] = [:]
        // "Münster" counts only as written: "Munster" is another town, and
        // a province of Ireland.
        var exactOwners: [String: Set<Int>] = [:]
        for (id, names) in namesOf.enumerated() {
            for name in names where !name.isEmpty {
                let chars = folded(name)
                guard !excluded.contains(chars), !reserved.contains(chars) else { continue }
                if places[id].isTown, townsSpelledExactly.contains(name) {
                    exactOwners[name, default: []].insert(id)
                    continue
                }
                owners[chars, default: []].insert(id)
                if written[chars] == nil || isAllCapitals(name) { written[chars] = name }
            }
        }
        var words = Set<[Character]>()
        for word in townWords {
            for variant in townVariants(of: word) { words.insert(folded(variant)) }
        }
        let common = Set(commonWords.map(folded)).union(words)
        for (chars, ids) in owners {
            let countries = ids.filter { places[$0].country == nil && byCode[places[$0].id] != nil }
            let chosen = countries.isEmpty ? ids : countries
            guard chosen.count == 1, let id = chosen.first else { continue }
            let name = written[chars] ?? ""
            entries.append(Entry(chars: chars, kind: .place(id), common: common.contains(chars),
                                 exact: isAllCapitals(name) ? name : nil))
        }
        for (name, ids) in exactOwners {
            guard ids.count == 1, let id = ids.first else { continue }
            let chars = folded(name)
            entries.append(Entry(chars: chars, kind: .place(id), common: common.contains(chars), exact: name))
        }

        // A short form counts when no place, town or name left out has it:
        // "Emmerich" and "Lindau", but not "Halle" (Saale and Westf.) or
        // "Naumburg" (a town in Hessen, and Naumburg (Saale)).
        var blocked = Set(owners.keys)
        for (_, names) in townLists {
            for name in names.components(separatedBy: "|") { blocked.insert(folded(name)) }
        }
        for name in townsLeftOut.union(exactOwners.keys).union(townsSpelledExactly) { blocked.insert(folded(name)) }
        var shortOwners: [[Character]: Set<Int>] = [:]
        for (id, names) in shortNamesOf {
            for name in names {
                let chars = folded(name)
                guard !blocked.contains(chars), !excluded.contains(chars), !reserved.contains(chars) else { continue }
                shortOwners[chars, default: []].insert(id)
            }
        }
        for (chars, ids) in shortOwners {
            guard ids.count == 1, let id = ids.first else { continue }
            entries.append(Entry(chars: chars, kind: .place(id), common: common.contains(chars), exact: nil))
        }

        var homonyms: [[Character]: Set<String>] = [:]
        for item in townHomonyms.components(separatedBy: "|") {
            let parts = item.components(separatedBy: ":")
            guard parts.count == 2 else { continue }
            let codes = Set(parts[1].components(separatedBy: " ").filter { !$0.isEmpty })
            for variant in townVariants(of: parts[0]) { homonyms[folded(variant), default: []].formUnion(codes) }
        }

        var index: [Character: [Entry]] = [:]
        for entry in entries where !entry.chars.isEmpty {
            index[entry.chars[0], default: []].append(entry)
        }
        return Table(places: places, byCode: byCode, regions: regions, homonyms: homonyms, words: words, index: index)
    }

    /// Every name of a Land: its 13 names, the other ways to write them,
    /// and "Nordrhein Westfalen" without the hyphen, as the tester wrote it.
    private static func regionNames(_ info: RegionInfo) -> [String] {
        let fields = info.names.components(separatedBy: "|")
        var result = fields.map { parse($0.isEmpty ? fields[0] : $0).match } + list(info.also)
        // As Taiwan writes it, with and without its 邦: "巴伐利亞邦", "提洛".
        if let taiwan = taiwanNames[fields[0]] {
            let name = parse(taiwan).match
            result.append(name)
            if name.hasSuffix("邦") { result.append(String(name.dropLast())) }
        }
        for name in result where name.contains("-") && name.unicodeScalars.allSatisfy({ $0.value < 0x0400 }) {
            result.append(name.replacingOccurrences(of: "-", with: " "))
        }
        return result
    }

    /// The ways a text may write a town's name: "Castrop-Rauxel" also as
    /// "Castrop Rauxel", "St. Ingbert" as "Sankt Ingbert", "Halle (Saale)"
    /// as "Halle/Saale", "Münster" as "Muenster".
    static func townVariants(of name: String) -> [String] {
        var result = [name]
        if name.contains("-") { result.append(name.replacingOccurrences(of: "-", with: " ")) }
        if name.contains("St. ") { result.append(name.replacingOccurrences(of: "St. ", with: "Sankt ")) }
        if name.contains("Sankt ") { result.append(name.replacingOccurrences(of: "Sankt ", with: "St. ")) }
        if let open = name.range(of: " ("), name.hasSuffix(")") {
            result.append(String(name[..<open.lowerBound]) + "/" + String(name[open.upperBound...].dropLast()))
        }
        guard name.contains(where: { "äöüÄÖÜß".contains($0) }) else { return result }
        for variant in result {
            var spelled = ""
            for character in variant {
                switch character {
                case "ä": spelled += "ae"
                case "ö": spelled += "oe"
                case "ü": spelled += "ue"
                case "Ä": spelled += "Ae"
                case "Ö": spelled += "Oe"
                case "Ü": spelled += "Ue"
                case "ß": spelled += "ss"
                default: spelled.append(character)
                }
            }
            result.append(spelled)
        }
        return result
    }

    /// The name without what official names add to tell towns apart:
    /// "Emmerich" for "Emmerich am Rhein", "Lindau" for "Lindau (Bodensee)",
    /// "Adorf" for "Adorf/Vogtl.".
    static func shortTownName(_ name: String) -> String? {
        guard name.contains(where: { $0 == " " || $0 == "/" }) else { return nil }
        let markers = [" (", "/", " am ", " an der ", " an den ", " in der ", " im ", " in ", " bei ", " ob der ",
                       " vor der ", " vorm ", " auf ", " a.d.", " a. d. "]
        var cut: String.Index?
        for marker in markers {
            guard let range = name.range(of: marker), range.lowerBound > name.startIndex else { continue }
            if cut.map({ range.lowerBound < $0 }) ?? true { cut = range.lowerBound }
        }
        return cut.map { String(name[..<$0]) }
    }

    /// "die^Azoren+": shown as "die Azoren" with a plural verb, found as "Azoren".
    private static func parse(_ field: String) -> (name: Name, match: String) {
        var text = field.trimmingCharacters(in: .whitespaces)
        let plural = text.hasSuffix("+")
        if plural { text.removeLast() }
        guard let caret = text.firstIndex(of: "^") else { return (Name(text: text, plural: plural), text) }
        let article = String(text[..<caret])
        let core = String(text[text.index(after: caret)...])
        let shown = article.hasSuffix("'") ? article + core : article + " " + core
        return (Name(text: shown, plural: plural), core)
    }

    private static func list(_ text: String) -> [String] {
        text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Foundation's name as a sentence shows it: "Congo - Kinshasa" without
    /// the spaced dash, "Myanmar (Burma)" without the old name, "о-ва"
    /// written out.
    private static func cleaned(_ name: String) -> String {
        var text = name
            .replacingOccurrences(of: " - ", with: "-")
            .replacingOccurrences(of: " \u{2013} ", with: "-")
            .replacingOccurrences(of: "о-ва", with: "острова")
            .replacingOccurrences(of: "о-в ", with: "остров ")
        if let open = text.range(of: " (") { text = String(text[..<open.lowerBound]) }
        return text
    }

    /// Foundation's name and the ways a text may write it: "Bosnia &
    /// Herzegovina" also with "and", "Myanmar (Burma)" also as "Burma".
    private static func variants(of name: String) -> [String] {
        let clean = cleaned(name)
        var result = [clean]
        if clean.contains(" & ") { result.append(clean.replacingOccurrences(of: " & ", with: " and ")) }
        if let open = name.range(of: " ("), let close = name.range(of: ")", range: open.upperBound..<name.endIndex) {
            result.append(String(name[open.upperBound..<close.lowerBound]))
        }
        return result
    }

    private static func isAllCapitals(_ name: String) -> Bool {
        let letters = name.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }
}
