//
//  PlacesWhere.swift
//  AIGoodbye
//
//  The questions `Places` answers beyond the continent, and the towns it
//  checks in an answer.
//
//  A German tester, in a chat with the smallest model, asked "Wo ist
//  Emmerich am Rhein?" and got "Emmerich liegt im Bundesland
//  Baden-Württemberg, Deutschland." (it is in Nordrhein-Westfalen); asked
//  "Ist Emmerich am Rhein nicht in Nordrhein Westfalen?", the model said
//  "Nein" and that the town does not belong to Nordrhein-Westfalen. Asked
//  next "Auf welchem Kontinent liegt" a stage name, it copied the app's own
//  answer from the turn before: "... liegt in Deutschland (Deutschland)."
//  So the app answers "Wo liegt X?", "In welchem Bundesland liegt X?" and
//  "Liegt X in Y?" for the places in its tables, says that a name from the
//  user's word list is a name and no place, and marks a sentence that puts
//  a town in the wrong Land.
//
//  As before, it stays quiet when unsure: a town that shares its name with
//  a municipality in another Land is not checked there ("Lindau liegt in
//  Schleswig-Holstein" is right for the village of Lindau), and a question
//  about a town and another country gets no "no", since a town of that
//  name may be there too (there is a Bocholt in Belgium).
//

import Foundation

nonisolated extension Places {

    // MARK: - What a question asks

    struct Asked {
        enum Kind {
            case continent, country, region, location
            /// "Liegt X in Y?", and whether it says "nicht".
            case yesNo(Target, negated: Bool)
        }

        enum Target {
            case area(Area)
            case place(Int)
        }

        enum Subject {
            /// A place of the table, and its name as the question wrote it,
            /// folded: "lindau" may be another Lindau, "lindau (bodensee)"
            /// may not.
            case place(Int, typed: [Character])
            /// A name from the user's word list, or a stage name such as
            /// "Igel-the-Lotti-Rocker".
            case name(String)
        }

        let kind: Kind
        let subject: Subject
    }

    /// "Nur den Kontinent", "nur das Land", "nur das Bundesland".
    struct Only {
        var continent = false
        var country = false
        var region = false
    }

    /// The kind of question `folded` asks, apart from a yes or no question.
    static func questionKind(_ folded: String) -> Asked.Kind? {
        if matches(Patterns.continentQuestion, folded) { return .continent }
        if matches(Patterns.countryQuestion, folded) { return .country }
        if matches(Patterns.regionQuestion, folded) { return .region }
        if matches(Patterns.whereQuestion, folded) { return .location }
        return nil
    }

    /// The one place or name `scan` asks about, when the rest of the
    /// sentence is only the question's words: "Wo liegt die Stadt Bocholt
    /// eigentlich?" but not "Wo liegt das Haus von Jonas?".
    static func askedSubject(in scan: Scan, knownNames: [String]) -> Asked.Subject? {
        guard let subject = askedThing(in: scan, knownNames: knownNames) else { return nil }
        if case .place(_, let typed) = subject, !isPlaceLike(typed, in: scan, knownNames: knownNames) { return nil }
        return subject
    }

    /// "Wo ist Achim?" asks for a man, "Wo liegt Achim?" for the town; "Where
    /// is Chad?" may ask for a man too. A place whose name is also a word
    /// or a first name counts only with a verb for places, and not when the
    /// word list has it as a name.
    static func isPlaceLike(_ typed: [Character], in scan: Scan, knownNames: [String]) -> Bool {
        guard table.words.contains(typed) || commonFolded.contains(typed) else { return true }
        if knownNames.contains(where: { folded($0.trimmingCharacters(in: .whitespacesAndNewlines)) == typed }) {
            return false
        }
        return matches(Patterns.placeVerb, String(scan.folded))
    }

    private static let commonFolded = Set(commonWords.map { folded($0) })

    private static func askedThing(in scan: Scan, knownNames: [String]) -> Asked.Subject? {
        var chars = scan.folded
        let name = nameSpan(in: scan, knownNames: knownNames)
        var ids = Set<Int>()
        var subject: Mention?
        for mention in scan.mentions {
            // A continent or a blocked name stays in the text and fails the
            // check below.
            guard case .place(let id) = mention.kind else { continue }
            if let name, name.range.overlaps(mention.folded), name.range != mention.folded {
                // A place inside a longer name: "Paris" in "Paris-the-Cat".
                for index in mention.folded { chars[index] = " " }
                continue
            }
            ids.insert(id)
            subject = mention
            for index in mention.folded { chars[index] = " " }
        }
        let result: Asked.Subject
        if let name, subject?.folded != name.range {
            guard ids.isEmpty else { return nil }
            for index in name.range { chars[index] = " " }
            result = .name(name.text)
        } else {
            // A word-list name that is a place's name is the place: the list
            // holds towns too, for the speech recognizer.
            guard ids.count == 1, let id = ids.first, let subject else { return nil }
            if table.places[id].isTown, followsArticle(subject, in: scan) { return nil }
            result = .place(id, typed: Array(scan.folded[subject.folded]))
        }
        var rest = String(chars)
        for pattern in Patterns.questionParts {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return onlyFillers(rest) ? result : nil
    }

    /// "Ist Emmerich am Rhein nicht in Nordrhein Westfalen?", "Is Bocholt
    /// in Bavaria?": the place or name asked about, and the continent,
    /// country or Land asked for.
    static func yesNoQuestion(in scan: Scan, knownNames: [String]) -> Asked? {
        let name = nameSpan(in: scan, knownNames: knownNames)
        let nameIsPlace = name.map { name in
            scan.mentions.contains { $0.folded == name.range && $0.kind != .blocker }
        } ?? false
        var things: [(range: Range<Int>, subject: Asked.Subject?, target: Asked.Target?)] = []
        if let name, !nameIsPlace { things.append((name.range, .name(name.text), nil)) }
        for mention in scan.mentions {
            if let name, !nameIsPlace, name.range.overlaps(mention.folded) { continue }
            switch mention.kind {
            case .blocker:
                return nil
            case .area(let area):
                things.append((mention.folded, nil, .area(area)))
            case .place(let id):
                if table.places[id].isTown, followsArticle(mention, in: scan) { return nil }
                things.append((mention.folded, .place(id, typed: Array(scan.folded[mention.folded])), .place(id)))
            }
        }
        things.sort { $0.range.lowerBound < $1.range.lowerBound }
        guard things.count == 2, let subject = things[0].subject, let target = things[1].target else { return nil }
        if case .place(_, let typed) = subject, !isPlaceLike(typed, in: scan, knownNames: knownNames) { return nil }
        if case .place(let id) = target {
            guard table.places[id].isRegion || isCountry(id) else { return nil }
        }
        let marks: [(Range<Int>, Character)] = [(things[0].range, "\u{E000}"), (things[1].range, "\u{E001}")]
        guard let skeleton = questionSkeleton(scan, marks: marks), matches(Patterns.yesNo, skeleton) else { return nil }
        // "是不是", "喺唔喺": asking, not saying no.
        let plain = skeleton.replacingOccurrences(of: Patterns.eitherWay, with: " ", options: .regularExpression)
        return Asked(kind: .yesNo(target, negated: matches(Patterns.negation, plain)), subject: subject)
    }

    /// The question with marks for its two names, without greetings and the
    /// question mark; nil when it is no question.
    static func questionSkeleton(_ scan: Scan, marks: [(Range<Int>, Character)]) -> String? {
        var text = scan.skeleton(marks: marks)
        text = text.replacingOccurrences(of: #"^[¿¡]+ ?"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: Patterns.questionLead, with: "", options: .regularExpression)
        let asked = text.range(of: #"[?？;\x{037E}]+$"#, options: .regularExpression)
        if let asked { text.removeSubrange(asked) }
        text = text.trimmingCharacters(in: .whitespaces)
        guard asked != nil || matches(#"(?:か|까|요|니|吗|嗎|呢|呀|啊|㗎|吧)$"#, text) else { return nil }
        return text
    }

    /// A name from the user's word list in `scan`, written as in the list,
    /// or a stage name with an English article inside
    /// ("Igel-the-Lotti-Rocker"), as written: the longest.
    static func nameSpan(in scan: Scan, knownNames: [String]) -> (range: Range<Int>, text: String)? {
        let folded = scan.folded
        var best: (range: Range<Int>, text: String?)? = stageNameRange(in: folded).map { ($0, nil) }
        for name in knownNames {
            let listed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let chars = Places.folded(listed)
            guard chars.count >= 2, chars.count <= folded.count else { continue }
            for start in 0...(folded.count - chars.count) where folded[start] == chars[0] {
                let end = start + chars.count
                guard folded[start..<end].elementsEqual(chars),
                      start == 0 || !isAlphanumeric(folded[start - 1]),
                      end == folded.count || !isAlphanumeric(folded[end]) else { continue }
                if (best?.range.count ?? 0) < chars.count { best = (start..<end, listed) }
            }
        }
        guard let best else { return nil }
        let original = scan.origin[best.range.lowerBound]..<(scan.origin[best.range.upperBound - 1] + 1)
        return (best.range, best.text ?? String(scan.original[original]))
    }

    /// "igel-the-lotti-rocker": a hyphenated name with "the" inside, but not
    /// "stow-on-the-wold", a town in England.
    static func stageNameRange(in folded: [Character]) -> Range<Int>? {
        let marker: [Character] = ["-", "t", "h", "e", "-"]
        func isNamePart(_ character: Character) -> Bool {
            character.isLetter || character.isNumber || character == "-"
        }
        var index = 0
        while index + marker.count <= folded.count {
            guard folded[index..<index + marker.count].elementsEqual(marker) else {
                index += 1
                continue
            }
            var start = index
            while start > 0, isNamePart(folded[start - 1]) { start -= 1 }
            var end = index + marker.count
            while end < folded.count, isNamePart(folded[end]) { end += 1 }
            while end > index + marker.count, folded[end - 1] == "-" { end -= 1 }
            var wordStart = index
            while wordStart > start, folded[wordStart - 1] != "-" { wordStart -= 1 }
            let word = String(folded[wordStart..<index])
            if !word.isEmpty, end > index + marker.count, !placeLinks.contains(word) {
                return start..<end
            }
            index = end
        }
        return nil
    }

    /// The words before "the" in English place names: Stow-on-the-Wold,
    /// Walton-on-the-Naze, Bourton-on-the-Water.
    static let placeLinks: Set<String> = [
        "on", "in", "at", "by", "upon", "under", "over", "of", "near", "next", "to", "from", "with", "super",
    ]

    /// "Wo ist das Essen?": a town's name after an article is a word.
    static func followsArticle(_ mention: Mention, in scan: Scan) -> Bool {
        var end = mention.folded.lowerBound
        while end > 0, scan.folded[end - 1] == " " { end -= 1 }
        var start = end
        while start > 0, scan.folded[start - 1].isLetter { start -= 1 }
        guard start < end else { return false }
        return articles.contains(String(scan.folded[start..<end]))
    }

    static let articles: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "the", "a", "an", "le",
        "la", "les", "un", "une", "el", "los", "las", "una", "il", "lo", "gli", "uno", "o", "os", "as", "um", "uma",
        "η", "ο", "το", "οι", "τα",
    ]

    static func isCountry(_ id: Int) -> Bool {
        let place = table.places[id]
        return place.country == nil && table.byCode[place.id] == id
    }

    // MARK: - The answer

    /// The app's answer to `asked`, or nil when the table does not settle it.
    static func reply(to asked: Asked, only: Only, language: AppLanguage) -> String? {
        let phrases = Phrases.for(language)
        let locating = Locating.for(language)
        switch asked.subject {
        case .name(let name):
            return finished(locating.notAPlace.replacingOccurrences(of: "{name}", with: name))
        case .place(let id, let typed):
            let place = table.places[id]
            switch asked.kind {
            case .continent:
                if only.continent { return finished(phrases.list(place.areas, locative: false) + phrases.stop) }
                return phrases.fill(phrases.statement, place: place.name(language), areas: place.areas,
                                    country: place.country.map { countryName($0, language: language) })
            case .country:
                // "In welchem Land liegt Kenia?" is no question for the table.
                guard let code = place.country, let country = table.byCode[code] else { return nil }
                if only.country { return finished(countryName(code, language: language) + phrases.stop) }
                return finished(statement(place, main: table.places[country], outer: nil,
                                          note: continents(of: place, language), language: language))
            case .region:
                if place.isRegion { return finished(ownRegion(place, language: language)) }
                guard let region = regionPlace(of: place) else { return nil }
                if only.region { return finished(region.bareName(language) + phrases.stop) }
                return finished(whereStatement(place, language: language))
            case .location:
                return finished(whereStatement(place, language: language))
            case .yesNo(let target, let negated):
                guard let result = yesNo(id, typed: typed, target: target, language: language) else { return nil }
                var particle = ""
                if let yes = result.yes {
                    particle = yes ? (negated ? locating.yesToNot : locating.yes)
                                   : (negated ? locating.noToNot : locating.no)
                }
                return finished(particle + result.text)
            }
        }
    }

    /// Whether the place is in the target, and the sentence that says where
    /// it is; `yes` is nil when the sentence answers without a yes or no.
    private static func yesNo(_ id: Int, typed: [Character], target: Asked.Target,
                              language: AppLanguage) -> (yes: Bool?, text: String)? {
        let place = table.places[id]
        let phrases = Phrases.for(language)
        switch target {
        case .area(let area):
            let inside = !Set(place.areas).isDisjoint(with: area.covers)
            // Madeira on the African plate: neither yes nor no.
            guard inside || place.accepted.isDisjoint(with: area.covers) else { return nil }
            let text = phrases.fillRaw(phrases.statement, place: place.name(language), areas: place.areas,
                                       country: place.country.map { countryName($0, language: language) })
            return (inside, text)
        case .place(let targetID):
            let target = table.places[targetID]
            guard targetID != id, !isCountry(id) else { return nil }
            if target.isRegion {
                // "Liegt Berlin in Brandenburg?"
                if place.isRegion { return (false, ownRegion(place, language: language)) }
                if let region = regionPlace(of: place) {
                    let text = statement(place, main: region, outer: countryPlace(of: place), note: nil,
                                         language: language)
                    if place.region == target.region { return (true, text) }
                    // "Liegt Lindau in Schleswig-Holstein?": a Lindau is.
                    if let other = target.region, homonymRegions(typed, of: place).contains(other) { return nil }
                    return (false, text)
                }
                guard let country = place.country, country != target.country else { return nil }
                return (false, whereStatement(place, language: language))
            }
            guard isCountry(targetID), let country = place.country else { return nil }
            if country == target.id { return (true, whereStatement(place, language: language)) }
            if place.isTown {
                let text = Locating.for(language).onlyKnown
                    .replacingOccurrences(of: "{place}", with: place.name(language).text)
                    .replacingOccurrences(of: "{at}", with: whereChain(place, language: language))
                return (nil, text)
            }
            return (false, whereStatement(place, language: language))
        }
    }

    /// "Emmerich am Rhein liegt in Nordrhein-Westfalen, Deutschland
    /// (Europa).", "Mallorca liegt in Spanien (Europa).", "Spanien liegt in
    /// Europa.", without the capital at the start.
    static func whereStatement(_ place: Place, language: AppLanguage) -> String {
        guard place.country != nil else {
            let phrases = Phrases.for(language)
            return phrases.fillRaw(phrases.statement, place: place.name(language), areas: place.areas)
        }
        let name = place.name(language)
        let phrases = Phrases.for(language)
        return Locating.for(language).statement
            .replacingOccurrences(of: "{place}", with: name.text)
            .replacingOccurrences(of: "{verb}", with: name.plural ? phrases.plural : phrases.singular)
            .replacingOccurrences(of: "{at}", with: whereChain(place, language: language))
    }

    /// "in Nordrhein-Westfalen, Deutschland (Europa)".
    private static func whereChain(_ place: Place, language: AppLanguage) -> String {
        let note = continents(of: place, language)
        guard let country = countryPlace(of: place) else { return note }
        if !place.isRegion, let region = regionPlace(of: place) {
            return at(region, outer: country, note: note, language: language)
        }
        return at(country, outer: nil, note: note, language: language)
    }

    /// The place and where it is: "Emmerich am Rhein liegt in
    /// Nordrhein-Westfalen (Deutschland)", without the capital at the start.
    static func statement(_ place: Place, main: Place, outer: Place?, note: String?,
                          language: AppLanguage) -> String {
        let name = place.name(language)
        let phrases = Phrases.for(language)
        return Locating.for(language).statement
            .replacingOccurrences(of: "{place}", with: name.text)
            .replacingOccurrences(of: "{verb}", with: name.plural ? phrases.plural : phrases.singular)
            .replacingOccurrences(of: "{at}", with: at(main, outer: outer, note: note, language: language))
    }

    /// "in Nordrhein-Westfalen, Deutschland (Europa)", "Rhénanie-du-Nord-
    /// Westphalie (Allemagne)", "ドイツのノルトライン＝ヴェストファーレン州".
    static func at(_ main: Place, outer: Place?, note: String?, language: AppLanguage) -> String {
        let locating = Locating.for(language)
        let phrases = Phrases.for(language)
        func noted(_ text: String) -> String { phrases.countryNote.replacingOccurrences(of: "{name}", with: text) }
        var text: String
        switch locating.style {
        case .eastAsian:
            text = (outer.map { $0.bareName(language) + locating.joiner } ?? "") + main.bareName(language)
        case .preposition, .label:
            text = locating.style == .label
                ? main.bareName(language) : locative(main.name(language), language: language)
            if let outer { text += note == nil ? noted(outer.bareName(language)) : ", " + outer.bareName(language) }
        }
        if let note { text += noted(note) }
        return text
    }

    /// "in Spanien", "im Saarland", "in der Schweiz", "in den Niederlanden";
    /// "in the United States"; "en el Reino Unido".
    static func locative(_ name: Name, language: AppLanguage) -> String {
        guard language == .german else { return Locating.for(language).preposition + name.text }
        if let known = germanPluralLocatives[name.text] { return known }
        var words = name.text.components(separatedBy: " ")
        guard words.count >= 2, let article = words.first, ["der", "die", "das"].contains(article), !name.plural else {
            return "in " + name.text
        }
        words.removeFirst()
        // "das Vereinigte Königreich": "im Vereinigten Königreich".
        for index in words.indices.dropLast()
        where words[index].hasSuffix("e") && words[index].first?.isUppercase == true {
            words[index] += "n"
        }
        return (article == "die" ? "in der " : "im ") + words.joined(separator: " ")
    }

    static let germanPluralLocatives: [String: String] = [
        "die Vereinigten Arabischen Emirate": "in den Vereinigten Arabischen Emiraten",
        "die Ålandinseln": "auf den Ålandinseln", "die Bahamas": "auf den Bahamas",
        "die Färöer": "auf den Färöern",
        "die Komoren": "auf den Komoren", "die Marshallinseln": "auf den Marshallinseln",
        "die Malediven": "auf den Malediven", "die Niederlande": "in den Niederlanden",
        "die Philippinen": "auf den Philippinen", "die Salomonen": "auf den Salomonen",
        "die Seychellen": "auf den Seychellen", "die Vereinigten Staaten": "in den Vereinigten Staaten",
        "die Azoren": "auf den Azoren",
    ]

    /// "Berlin ist selbst ein Bundesland (Deutschland)", without the
    /// capital at the start.
    static func ownRegion(_ place: Place, language: AppLanguage) -> String {
        Locating.for(language).ownRegion
            .replacingOccurrences(of: "{place}", with: place.name(language).text)
            .replacingOccurrences(of: "{country}", with: countryPlace(of: place)?.bareName(language) ?? "")
    }

    static func continents(of place: Place, _ language: AppLanguage) -> String {
        Phrases.for(language).list(place.areas, locative: false)
    }

    static func regionPlace(of place: Place) -> Place? {
        place.region.flatMap { table.regions[$0] }.map { table.places[$0] }
    }

    static func countryPlace(of place: Place) -> Place? {
        place.country.flatMap { table.byCode[$0] }.map { table.places[$0] }
    }

    /// The other Länder with a municipality of the name as written: "lindau"
    /// is also in Schleswig-Holstein.
    static func homonymRegions(_ typed: [Character], of place: Place) -> Set<String> {
        var regions = table.homonyms[typed] ?? []
        if let own = place.region { regions.remove(own) }
        return regions
    }

    // MARK: - Towns in an answer

    struct RegionClaim {
        let town: Place
        /// The Land the sentence names; nil when it says the town is not in
        /// its own.
        let wrong: Place?
    }

    /// The towns of a sentence the app may check, for "Es gehört nicht zu
    /// Nordrhein-Westfalen." right after it.
    static func checkableTowns(in scan: Scan) -> [Int] {
        scan.mentions.compactMap { mention in
            guard case .place(let id) = mention.kind,
                  isCheckable(id, typed: Array(scan.folded[mention.folded])) else { return nil }
            return id
        }
    }

    /// A town whose Land is sure, written as `typed`: not a word, and no
    /// other municipality of that name in another Land.
    static func isCheckable(_ id: Int, typed: [Character]) -> Bool {
        let place = table.places[id]
        guard place.region != nil, !place.isRegion, !table.words.contains(typed) else { return false }
        return homonymRegions(typed, of: place).isEmpty
    }

    /// A sentence that puts a town in a Land it is not in ("Emmerich liegt
    /// im Bundesland Baden-Württemberg, Deutschland.") or says it is not in
    /// its own ("Emmerich am Rhein gehört nicht zu Nordrhein-Westfalen.").
    /// `previous` are the towns of the sentence before, for "Es gehört nicht
    /// zu Nordrhein-Westfalen."
    static func regionClaim(in scan: Scan, previous: [Int]) -> RegionClaim? {
        guard scan.original.count <= 400 else { return nil }
        var town: (mention: Mention, id: Int)?
        var region: (mention: Mention, id: Int)?
        var country: (mention: Mention, id: Int)?
        for mention in scan.mentions {
            // A continent or a blocked name: not this kind of sentence.
            guard case .place(let id) = mention.kind else { return nil }
            let place = table.places[id]
            if place.isRegion {
                guard region == nil else { return nil }
                region = (mention, id)
            } else if isCountry(id) {
                guard country == nil else { return nil }
                country = (mention, id)
            } else if place.region != nil {
                guard town == nil else { return nil }
                town = (mention, id)
            } else {
                return nil
            }
        }
        guard let region else { return nil }
        let subject: Int
        if let town {
            guard isCheckable(town.id, typed: Array(scan.folded[town.mention.folded])) else { return nil }
            subject = town.id
        } else {
            // Every town of the sentence before in one Land: whichever "es"
            // means, it is in that Land.
            guard let first = previous.first,
                  previous.allSatisfy({ table.places[$0].region == table.places[first].region }) else { return nil }
            subject = first
        }
        let place = table.places[subject]
        if let country, table.places[country.id].id != place.country { return nil }
        var marks: [(Range<Int>, Character)] = [(region.mention.folded, "\u{E001}")]
        if let town { marks.append((town.mention.folded, "\u{E000}")) }
        if let country { marks.append((country.mention.folded, "\u{E002}")) }
        var skeleton = scan.skeleton(marks: marks)
        if town == nil {
            let named = skeleton.replacingOccurrences(of: Patterns.pronounSubject, with: "\u{E000}",
                                                      options: .regularExpression)
            guard named != skeleton else { return nil }
            skeleton = named
        }
        let target = table.places[region.id]
        if target.region == place.region {
            return matches(Patterns.regionDenied, skeleton) ? RegionClaim(town: place, wrong: nil) : nil
        }
        guard !matches(Patterns.negation, skeleton), matches(Patterns.regionClaim, skeleton) else { return nil }
        return RegionClaim(town: place, wrong: target)
    }

    /// "Emmerich am Rhein liegt in Nordrhein-Westfalen."
    static func regionMark(_ claim: RegionClaim, language: AppLanguage) -> String {
        guard let region = regionPlace(of: claim.town) else { return "" }
        return finished(statement(claim.town, main: region, outer: nil, note: nil, language: language))
    }

    /// "Emmerich am Rhein liegt in Nordrhein-Westfalen, nicht in
    /// Baden-Württemberg."
    static func regionCorrection(_ claim: RegionClaim, language: AppLanguage) -> String {
        guard let region = regionPlace(of: claim.town) else { return "" }
        guard let wrong = claim.wrong else { return regionMark(claim, language: language) }
        let locating = Locating.for(language)
        let phrases = Phrases.for(language)
        let name = claim.town.name(language)
        let wrongText = locating.style == .preposition
            ? locative(wrong.name(language), language: language) : wrong.bareName(language)
        return finished(locating.correction
            .replacingOccurrences(of: "{place}", with: name.text)
            .replacingOccurrences(of: "{verb}", with: name.plural ? phrases.plural : phrases.singular)
            .replacingOccurrences(of: "{at}", with: at(region, outer: nil, note: nil, language: language))
            .replacingOccurrences(of: "{wrong}", with: wrongText))
    }
}
