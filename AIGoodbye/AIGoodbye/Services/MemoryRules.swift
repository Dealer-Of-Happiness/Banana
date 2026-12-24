//
//  MemoryRules.swift
//  AIGoodbye
//
//  What kind of fact a sentence is: "Ich heiße ...", "I live in ...", "Mi
//  hija se llama ...", in every app language. One table, read by two
//  callers:
//
//  - `MemoryStore`, to file a fact under a category and to notice that a
//    new fact is about the same single thing as an old one (a name, a home
//    town, a job), so the new one replaces the old instead of both being
//    kept and the model reading two home towns.
//  - `MemoryExtractor`, to notice in a normal message something worth
//    offering to remember.
//
//  A rule is a pattern for the start of a clause. Nothing here decides
//  whether a sentence is safe to suggest (a question, a quotation, a story):
//  that is the extractor's part.
//

import Foundation

nonisolated enum MemoryRules {

    /// A thing a person has one of. Two facts with the same slot (and the
    /// same detail, where a slot has one) are about the same thing.
    enum Slot: String, Sendable, CaseIterable {
        case name, callName, formality, home, origin, birthplace, birthday, age
        case job, employer, studies, diet, nativeLanguage, language, answerLength
        /// With a detail: "relation:spouse", "relation:mother".
        case relation
        /// With a detail: "favorite:farbe", "favorite:color".
        case favorite
    }

    struct Match: Sendable, Equatable {
        let category: MemoryFact.Category
        /// "home", "relation:spouse", "favorite:color"; nil for facts a
        /// person can have several of (an allergy, a daughter, a hobby).
        let slotKey: String?
    }

    // MARK: - Lookup

    /// The first rule that fits the start of `clause`.
    ///
    /// - Parameter includingThirdPerson: also the forms a model writes when
    ///   it lists facts ("The user lives in ..."). Off when reading the
    ///   user's own message.
    static func match(_ clause: String, includingThirdPerson: Bool = true) -> Match? {
        let text = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for rule in rules where includingThirdPerson || !rule.thirdPerson {
            guard let found = rule.regex.firstMatch(in: text, options: [.anchored], range: range) else { continue }
            guard let slot = rule.slot else { return Match(category: rule.category, slotKey: nil) }
            switch slot {
            case .relation, .favorite:
                let detailRange = found.range(withName: "k")
                guard detailRange.location != NSNotFound, let swiftRange = Range(detailRange, in: text) else {
                    return Match(category: rule.category, slotKey: nil)
                }
                let detail = MemoryText.fold(String(text[swiftRange]))
                    .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                if slot == .relation {
                    // Only relations a person has one of take a slot: two
                    // daughters are two facts, two wives a correction.
                    let key = singleRelations[detail].map { "relation:" + $0 }
                    return Match(category: rule.category, slotKey: key)
                }
                return Match(category: rule.category, slotKey: detail.isEmpty ? nil : "favorite:" + detail)
            default:
                return Match(category: rule.category, slotKey: slot.rawValue)
            }
        }
        return nil
    }

    /// The single thing `text` is about, or nil.
    static func slotKey(of text: String) -> String? {
        match(text)?.slotKey
    }

    /// The category a fact saved without one is filed under.
    static func category(of text: String) -> MemoryFact.Category {
        match(text)?.category ?? .other
    }

    /// Patterns of the table that did not compile. Empty; checked by a test,
    /// because a pattern that fails to compile would otherwise only be a
    /// sentence that is silently never recognised.
    static var brokenPatterns: [String] {
        specs.filter { (try? NSRegularExpression(pattern: lead + "(?:" + $0.pattern + ")", options: [.caseInsensitive])) == nil }
            .map(\.pattern)
    }

    // MARK: - Table

    private struct Rule: Sendable {
        let category: MemoryFact.Category
        let slot: Slot?
        let thirdPerson: Bool
        let regex: NSRegularExpression
    }

    private struct Spec: Sendable {
        let category: MemoryFact.Category
        let slot: Slot?
        let pattern: String
        var thirdPerson = false
    }

    private static func me(_ slot: Slot?, _ pattern: String) -> Spec { Spec(category: .aboutMe, slot: slot, pattern: pattern) }
    private static func pref(_ slot: Slot?, _ pattern: String) -> Spec { Spec(category: .preferences, slot: slot, pattern: pattern) }
    private static func people(_ slot: Slot?, _ pattern: String) -> Spec { Spec(category: .people, slot: slot, pattern: pattern) }
    private static func work(_ slot: Slot?, _ pattern: String) -> Spec { Spec(category: .work, slot: slot, pattern: pattern) }
    private static func third(_ category: MemoryFact.Category, _ slot: Slot?, _ pattern: String) -> Spec {
        Spec(category: category, slot: slot, pattern: pattern, thirdPerson: true)
    }

    /// Words a sentence may open with before it says anything: a greeting,
    /// "by the way", "übrigens".
    private static let lead = #"^(?:(?:hi|hello|hey|hallo|hej|servus|moin|salut|bonjour|hola|ciao|ol[aá]|привет|привіт|γεια|übrigens|uebrigens|btw|by\s+the\s+way|fyi|also|and|und|so|well|ok(?:ay)?|ps|p\.s\.|zur\s+info|oh|ach|au\s+fait|por\s+cierto|a\s+proposito|aliás|кстати|до\s+речі)[,:!.]?\s+)*"#

    private static let rules: [Rule] = specs.compactMap { spec in
        guard let regex = try? NSRegularExpression(pattern: lead + "(?:" + spec.pattern + ")", options: [.caseInsensitive]) else {
            return nil
        }
        return Rule(category: spec.category, slot: spec.slot, thirdPerson: spec.thirdPerson, regex: regex)
    }

    /// German and English first: they are what most users write, and the
    /// first rule that fits wins.
    private static let specs: [Spec] = german + english + labels + thirdPerson
        + french + spanish + italian + portuguese + russian + ukrainian + greek
        + japanese + korean + chinese

    // MARK: German

    private static let relDE = #"tochter|sohn|frau|ehefrau|mann|ehemann|partner(?:in)?|freund(?:in)?|verlobte[rn]?|lebensgefährt(?:e|in)|mutter|mama|mami|vater|papa|papi|bruder|schwester|oma|opa|gro(?:ß|ss)mutter|gro(?:ß|ss)vater|enkel(?:in)?|tante|onkel|cousin(?:e)?|nichte|neffe|beste[rn]?\s+freund(?:in)?|chef(?:in)?|kolleg(?:e|in)|mitbewohner(?:in)?|nachbar(?:in)?|hund|hündin|katze|kater|haustier|pferd|kind|baby"#
    private static let relDEMany = #"tochter|töchter|sohn|söhne|kind(?:er)?|bruder|brüder|schwestern?|geschwister|hunde?|katzen?|kater|haustiere?|pferde?|babys?|zwillinge|enkel(?:kinder)?|kaninchen|hamster|wellensittiche?|vogel|vögel"#
    private static let jobsDE = #"entwickler|softwareentwickler|programmierer|ingenieur|lehrer|krankenpfleger|krankenschwester|pfleger|arzt|ärztin|student|schüler|azubi|designer|anwalt|anwältin|rechtsanwalt|rechtsanwältin|buchhalter|architekt|wissenschaftler|forscher|autor|journalist|künstler|musiker|fotograf|koch|köchin|schreiner|tischler|elektriker|installateur|mechaniker|fahrer|pilot|landwirt|bauer|bäuerin|apotheker|zahnarzt|zahnärztin|berater|freiberufler|übersetzer|bibliothekar|professor|sanitäter|polizist|verkäufer|unternehmer|rentner|handwerker|erzieher|informatiker|kaufmann|kauffrau|hausfrau|hausmann"#
    /// A place after "aus": not "aus dem Urlaub" or "aus Versehen", but
    /// the countries that take an article.
    private static let placeDE = #"(?:der\s+(?:schweiz|türkei|ukraine|slowakei|mongolei)|den\s+(?:usa|niederlanden|philippinen)|dem\s+(?:iran|irak|libanon|kosovo|sudan)|(?!dem\b|der\b|den\b|einem\b|einer\b|versehen\b|prinzip\b|spa(?:ß|ss)\b|langeweile\b|überzeugung\b|neugier\b|gewohnheit\b|zufall\b)\S)"#
    private static let endDE = #"\s*[.!]?$"#
    private static let standingDE = #"immer|ab\s+jetzt|ab\s+sofort|künftig|in\s+zukunft|grundsätzlich|nur\s+noch|von\s+jetzt\s+an"#

    private static let german: [Spec] = [
        me(.name, #"ich\s+hei(?:ß|ss)e\s+\S"#),
        me(.name, #"mein\s+(?:vor)?name\s+(?:ist|lautet)\s+\S"#),
        me(.name, #"(?:man|alle|meine\s+freunde)\s+nenn(?:t|en)\s+mich\s+\S"#),
        pref(.callName, #"(?:bitte\s+)?nenn(?:e|t)?\s+mich\s+(?:bitte\s+)?(?:einfach\s+)?\S"#),
        pref(.callName, #"du\s+(?:kannst|darfst)\s+mich\s+\S+\s+nennen"#),
        pref(.callName, #"sag\s+(?:einfach\s+|ruhig\s+)?\S+\s+zu\s+mir"#),
        pref(.formality, #"(?:bitte\s+)?(?:duz|siez)e?\s+mich"#),
        pref(.formality, #"du\s+(?:kannst|darfst)\s+mich\s+(?:ruhig\s+|gern(?:e)?\s+)?(?:duzen|siezen)"#),
        pref(.formality, #"sag\s+(?:ruhig\s+|bitte\s+)?(?:du|sie)\s+zu\s+mir"#),
        me(.birthday, #"ich\s+(?:bin|wurde)\s+am\s+\d[\d\p{L}. ]*\s+geboren"#),
        me(.birthday, #"ich\s+(?:bin|wurde)\s+(?:im\s+jahr\s+)?\d{4}\s+geboren"#),
        me(.birthday, #"ich\s+habe\s+am\s+\S.*\s+geburtstag"#),
        me(.birthday, #"mein\s+geburtstag\s+ist\s+\S"#),
        me(.birthday, #"ich\s+bin\s+jahrgang\s+\d"#),
        me(.birthplace, #"ich\s+(?:bin|wurde)\s+in\s+\S+(?:\s+\S+){0,3}\s+geboren"#),
        me(.age, #"ich\s+bin\s+\d{1,3}(?:\s+jahre(?:\s+alt)?\b|\s*(?:$|[.,!]))"#),
        me(.home, #"ich\s+(?:wohne|lebe)\s+(?:jetzt\s+|nun\s+|derzeit\s+|aktuell\s+|zurzeit\s+|inzwischen\s+|seit\s+\S+(?:\s+\S+)?\s+)?(?:in|bei|auf|am|an|nahe)\s+\S"#),
        me(.home, #"ich\s+bin\s+(?:letztes\s+jahr\s+|vor\s+kurzem\s+|gerade\s+|jetzt\s+)?nach\s+\S+(?:\s+\S+)?\s+(?:um)?gezogen"#),
        me(.home, #"mein\s+wohnort\s+ist\s+\S"#),
        me(.home, #"ich\s+bin\s+in\s+\S+(?:\s+\S+)?\s+zu\s?hause"#),
        me(.origin, #"ich\s+(?:komme|stamme|bin)\s+(?:ursprünglich\s+|eigentlich\s+|gebürtig\s+)?aus\s+"# + placeDE),
        me(.origin, #"meine\s+heimat(?:stadt)?\s+ist\s+\S"#),
        me(.origin, #"ich\s+bin\s+in\s+\S+(?:\s+\S+)?\s+aufgewachsen"#),
        work(.job, #"ich\s+arbeite\s+(?:\p{L}+\s+){0,2}?als\s+\S"#),
        work(.job, #"ich\s+bin\s+(?:von\s+beruf\s+)?(?:\p{L}+\s+)?(?:"# + jobsDE + #")(?:in)?(?:\s|$|[.,!])"#),
        work(.job, #"ich\s+bin\s+von\s+beruf\s+\S"#),
        work(.job, #"mein\s+beruf\s+ist\s+\S"#),
        work(.job, #"beruflich\s+bin\s+ich\s+\S"#),
        work(.job, #"ich\s+bin\s+(?:als\s+\S+\s+tätig|in\s+rente|pensioniert|selbst(?:st)?ändig|arbeitslos|arbeitssuchend)"#),
        work(.employer, #"ich\s+arbeite\s+(?:\p{L}+\s+){0,2}?(?:bei|für)\s+\S"#),
        work(.employer, #"mein\s+arbeitgeber\s+ist\s+\S"#),
        work(.employer, #"ich\s+bin\s+bei\s+\S+(?:\s+\S+)?\s+(?:angestellt|beschäftigt|tätig)"#),
        work(nil, #"ich\s+arbeite\s+(?:\p{L}+\s+){0,2}?(?:in\s+der|im|in|von\s+zu\s?hause)\s+\S"#),
        work(.studies, #"ich\s+studiere\s+\S"#),
        work(.studies, #"ich\s+mache\s+(?:gerade\s+|derzeit\s+)?(?:eine\s+ausbildung|mein\s+abitur|meinen\s+(?:bachelor|master))"#),
        work(nil, #"ich\s+gehe\s+(?:noch\s+)?(?:zur\s+schule|in\s+die\s+\S+\s+klasse)"#),
        me(nil, #"ich\s+bin\s+(?:gegen\s+\S+(?:\s+\S+){0,2}\s+|auf\s+\S+(?:\s+\S+){0,2}\s+)?allergisch"#),
        me(nil, #"ich\s+hab(?:e)?\s+eine\s+\S*allergie"#),
        me(nil, #"ich\s+bin\s+\S*allergiker(?:in)?"#),
        me(nil, #"ich\s+vertrage\s+kein(?:e|en)?\s+\S"#),
        me(nil, #"ich\s+bin\s+(?:laktose|gluten|fruktose|histamin)\S*intolerant"#),
        me(.diet, #"ich\s+bin\s+(?:vegetarier(?:in)?|veganer(?:in)?|vegan|vegetarisch|pescetarier(?:in)?)"#),
        me(.diet, #"ich\s+(?:ernähre\s+mich|lebe|esse)\s+(?:vegan|vegetarisch)"#),
        me(nil, #"ich\s+(?:esse|trinke)\s+(?:kein(?:e|en)?|nie|niemals)\s+\S"#),
        me(.nativeLanguage, #"meine\s+muttersprache\s+ist\s+\S"#),
        me(nil, #"ich\s+spreche\s+(?!mit\b|über\b|von\b|zu\b|gerade\b|morgen\b|heute\b|gleich\b|da\b|nicht\s+(?:mit|über|von)\b)\S"#),
        people(.relation, #"mein(?:e)?\s+(?<k>"# + relDE + #")\s+hei(?:ß|ss)t\s+\S"#),
        people(.relation, #"der\s+name\s+meine[rs]\s+(?<k>"# + relDE + #")s?\s+(?:ist|lautet)\s+\S"#),
        people(nil, #"ich\s+hab(?:e)?\s+(?:eine?n?|zwei|drei|vier|fünf|sechs|\d+)\s+(?:\p{L}+\s+)?(?:"# + relDEMany + #")(?:\s|$|[.,!])"#),
        people(nil, #"mein(?:e)?\s+(?:"# + relDE + #")\s+(?:ist\s+\d{1,3}(?:\s|$|[.,!])|(?:wohnt|lebt|arbeitet|studiert)\s+\S)"#),
        pref(.answerLength, #"ich\s+(?:mag|bevorzuge|möchte|will|brauche|wünsche\s+mir)\s+(?:\p{L}+\s+)?(?:kurze|knappe|lange|ausführliche|kürzere|längere|detaillierte)\s+(?:antworten|erklärungen)"#),
        pref(.answerLength, #"(?:bitte\s+)?antworte\s+(?:mir\s+)?(?:bitte\s+)?(?:"# + standingDE + #")\s+(?:kurz|knapp|ausführlich|in\s+stichpunkten|in\s+ganzen\s+sätzen)"#),
        pref(.answerLength, #"(?:bitte\s+)?fass(?:e)?\s+dich\s+(?:bitte\s+)?(?:"# + standingDE + #")\s+kurz"#),
        pref(.language, #"(?:bitte\s+)?(?:antworte|schreib(?:e)?|sprich|rede)\s+(?:mir\s+|mit\s+mir\s+)?(?:bitte\s+)?(?:"# + standingDE + #")\s+(?:nur\s+)?(?:auf|in)\s+\S"#),
        pref(.language, #"meine\s+bevorzugte\s+sprache\s+ist\s+\S"#),
        pref(.language, #"ich\s+(?:möchte|will)\s+(?:"# + standingDE + #")\s+(?:auf|in)\s+\S+\s+(?:antworten|angesprochen)"#),
        pref(nil, #"(?:bitte\s+)?(?:antworte|schreib(?:e)?|erklär(?:e)?|sprich|rede|verwende|benutze|nutze)\s+(?:mir\s+|mit\s+mir\s+)?(?:bitte\s+)?(?:"# + standingDE + #")\s+\S"#),
        pref(.favorite, #"mein(?:e)?\s+lieblings(?<k>\p{L}+)\s+(?:ist|sind|hei(?:ß|ss)t)\s+\S"#),
        pref(nil, #"ich\s+(?:mag|liebe|hasse|bevorzuge)\s+(?!es\b|das\b|dies|dich\b|dein|wie\b|was\b|wenn\b|ihn\b|sie\b)\S"#),
        pref(nil, #"ich\s+(?:esse|trinke|höre|lese|spiele|koche|schaue|gucke|fahre|reise|wandere|laufe|schwimme|tanze|singe|male|fotografiere)\s+(?:sehr\s+|total\s+|am\s+liebsten\s+)?(?:gern(?:e)?|am\s+liebsten|lieber|ungern)(?:\s|$|[.,!])"#),
        pref(nil, #"ich\s+interessiere\s+mich\s+(?:sehr\s+)?für\s+\S"#),
        pref(nil, #"mein\s+hobby\s+ist\s+\S|meine\s+hobbys\s+sind\s+\S"#),

        // The same statements with the verb last: what "Merke dir, dass
        // ich in Lindau wohne" leaves to be saved is "ich in Lindau wohne",
        // and without these it would fill no slot and be filed under Other.
        me(.name, #"ich\s+(?!nicht\b)\S+(?:\s+\S+){0,3}\s+hei(?:ß|ss)e"# + endDE),
        me(.home, #"ich\s+(?:\S+\s+){0,3}?(?:in|bei|auf|am|an|nahe)\s+\S+(?:\s+\S+){0,2}\s+(?:wohne|lebe)"# + endDE),
        me(.home, #"ich\s+(?:\S+\s+){0,2}?nach\s+\S+(?:\s+\S+)?\s+(?:um)?gezogen\s+bin"# + endDE),
        me(.origin, #"ich\s+(?:ursprünglich\s+|eigentlich\s+)?aus\s+\S+(?:\s+\S+){0,2}\s+(?:komme|stamme|bin)"# + endDE),
        me(.birthday, #"ich\s+am\s+\S.*\s+(?:geboren\s+(?:bin|wurde)|geburtstag\s+habe)"# + endDE),
        me(.age, #"ich\s+\d{1,3}(?:\s+jahre(?:\s+alt)?)?\s+bin"# + endDE),
        work(.job, #"ich\s+(?:\S+\s+){0,2}?als\s+\S+(?:\s+\S+){0,3}\s+arbeite"# + endDE),
        work(.employer, #"ich\s+(?:\S+\s+){0,2}?(?:bei|für)\s+\S+(?:\s+\S+){0,3}\s+arbeite"# + endDE),
        work(.job, #"ich\s+(?:von\s+beruf\s+)?(?:\p{L}+\s+)?(?:"# + jobsDE + #")(?:in)?\s+bin"# + endDE),
        work(.studies, #"ich\s+\S+(?:\s+\S+){0,3}\s+studiere"# + endDE),
        me(.diet, #"ich\s+(?:vegetarier(?:in)?|veganer(?:in)?|vegan|vegetarisch)\s+bin"# + endDE),
        me(nil, #"ich\s+(?:gegen|auf)\s+\S+(?:\s+\S+){0,3}\s+allergisch\s+bin"# + endDE),
        me(nil, #"ich\s+\S+(?:\s+\S+){0,3}\s+spreche"# + endDE),
        people(.relation, #"mein(?:e)?\s+(?<k>"# + relDE + #")\s+\S+(?:\s+\S+){0,3}\s+hei(?:ß|ss)t"# + endDE),
        pref(.answerLength, #"ich\s+(?:\p{L}+\s+)?(?:kurze|knappe|lange|ausführliche|kürzere|längere|detaillierte)\s+(?:antworten|erklärungen)\s+(?:mag|bevorzuge|möchte|will|brauche)"# + endDE),
        pref(nil, #"ich\s+\S+(?:\s+\S+){0,4}\s+(?:mag|liebe|hasse|bevorzuge)"# + endDE),
    ]

    // MARK: English

    private static let relEN = #"daughter|son|wife|husband|spouse|partner|girlfriend|boyfriend|fianc[ée]e?|mother|mom|mum|mam|father|dad|brother|sister|grandmother|grandma|grandfather|grandpa|granddaughter|grandson|aunt|uncle|cousin|niece|nephew|best\s+friend|friend|boss|manager|colleague|coworker|roommate|flatmate|neighbou?r|dog|cat|pet|horse|child|kid|baby"#
    private static let relENMany = #"daughters?|sons?|brothers?|sisters?|siblings?|kids?|child(?:ren)?|dogs?|cats?|pets?|horses?|bab(?:y|ies)|twins|grandchild(?:ren)?|cousins?|rabbits?|hamsters?|budgies?|birds?"#
    private static let jobsEN = #"developer|programmer|engineer|teacher|nurse|doctor|physician|student|pupil|designer|lawyer|attorney|accountant|architect|scientist|researcher|writer|author|journalist|artist|musician|photographer|chef|cook|carpenter|electrician|plumber|mechanic|driver|pilot|farmer|pharmacist|dentist|consultant|freelancer|translator|librarian|professor|paramedic|firefighter|police\s+officer|salesperson|entrepreneur|retiree|pensioner|stay-at-home\s+(?:mom|dad|parent)"#
    private static let standingEN = #"always|from\s+now\s+on|in\s+future|in\s+the\s+future|going\s+forward"#
    /// A place after "from": not "from a family of teachers" or "from work".
    private static let placeEN = #"(?:the\s+(?:netherlands|us\b|usa|uk\b|united|philippines|czech)|(?!a\b|an\b|the\b|my\b|work\b|school\b|home\b|here\b|there\b)\S)"#
    private static let iAm = #"i(?:['’]?m|\s+am)"#

    private static let english: [Spec] = [
        me(.name, #"my\s+(?:first\s+|full\s+)?name(?:\s+is|['’]s)\s+(?!spelled\b|spelt\b|written\b|pronounced\b|on\b|in\b|at\b)\S"#),
        me(.name, iAm + #"\s+called\s+\S"#),
        me(.name, #"(?:people|everyone|everybody|my\s+friends)\s+calls?\s+me\s+\S"#),
        pref(.callName, #"(?:please\s+)?(?:just\s+)?call\s+me\s+\S"#),
        pref(.callName, #"you\s+can\s+call\s+me\s+\S"#),
        me(.birthday, #"i\s+was\s+born\s+on\s+\S"#),
        me(.birthday, #"i\s+was\s+born\s+in\s+(?:\d{4}|january|february|march|april|may|june|july|august|september|october|november|december)"#),
        me(.birthday, #"my\s+birthday\s+is\s+\S"#),
        me(.birthplace, #"i\s+was\s+born\s+(?:and\s+raised\s+)?in\s+\S"#),
        me(.age, iAm + #"\s+\d{1,3}(?:\s+years?\s+old\b|\s*(?:$|[.,!]))"#),
        me(.home, #"i\s+(?:currently\s+|now\s+)?(?:live|reside)\s+(?:in|at|near|on|outside)\s+\S"#),
        me(.home, iAm + #"\s+(?:currently\s+|now\s+)?(?:living|based)\s+(?:in|at|near)\s+\S"#),
        me(.home, #"i(?:['’]ve|\s+have)?\s+(?:just\s+|recently\s+)?moved\s+to\s+\S"#),
        me(.home, #"my\s+home\s*town\s+is\s+\S"#),
        me(.origin, iAm + #"\s+(?:originally\s+)?from\s+"# + placeEN),
        me(.origin, #"i\s+(?:come|came)\s+(?:originally\s+)?from\s+"# + placeEN),
        me(.origin, #"i\s+grew\s+up\s+in\s+\S"#),
        work(.job, #"i\s+work\s+(?:\p{L}+\s+){0,2}?as\s+\S"#),
        work(.job, iAm + #"\s+working\s+as\s+\S"#),
        work(.job, #"my\s+(?:job|profession|occupation)\s+is\s+\S"#),
        work(.job, iAm + #"\s+an?\s+(?:\p{L}+\s+){0,2}?(?:"# + jobsEN + #")(?:\s|$|[.,!])"#),
        work(.job, iAm + #"\s+(?:retired|self-employed|unemployed|between\s+jobs)"#),
        work(.employer, #"i\s+work\s+(?:\p{L}+\s+){0,2}?(?:at|for)\s+\S"#),
        work(.employer, iAm + #"\s+(?:working|employed)\s+(?:at|for|by)\s+\S"#),
        work(.employer, #"my\s+employer\s+is\s+\S"#),
        work(nil, #"i\s+work\s+(?:\p{L}+\s+){0,2}?(?:in\s+\S|from\s+home|remotely|part[-\s]time|full[-\s]time|night\s+shifts|shifts)"#),
        work(.studies, #"i\s+study\s+\S"#),
        work(.studies, iAm + #"\s+studying\s+\S"#),
        work(.studies, #"i\s+(?:go\s+to|attend)\s+(?:school|college|university|uni)\b"#),
        me(nil, iAm + #"\s+(?:severely\s+|very\s+|mildly\s+)?allergic\s+to\s+\S"#),
        me(nil, #"i\s+have\s+an?\s+(?:\p{L}+\s+)?allergy"#),
        me(nil, iAm + #"\s+(?:lactose|gluten|fructose)[-\s]intolerant"#),
        me(.diet, iAm + #"\s+(?:a\s+)?(?:vegetarian|vegan|pescatarian)"#),
        me(nil, #"i\s+(?:don['’]?t|do\s+not|never)\s+(?:eat|drink)\s+\S"#),
        me(.nativeLanguage, #"my\s+(?:native|first|mother)\s+(?:language|tongue)\s+is\s+\S"#),
        me(nil, #"i\s+speak\s+(?!to\b|with\b|about\b|for\b|of\b|from\b|at\b|on\b)\S"#),
        people(.relation, #"my\s+(?<k>"# + relEN + #")(?:['’]s\s+name\s+is|\s+is\s+(?:called|named))\s+\S"#),
        people(.relation, #"the\s+name\s+of\s+my\s+(?<k>"# + relEN + #")\s+is\s+\S"#),
        people(nil, #"i\s+have\s+(?:a|an|one|two|three|four|five|six|\d+)\s+(?:\p{L}+\s+)?(?:"# + relENMany + #")(?:\s|$|[.,!])"#),
        people(nil, #"my\s+(?:"# + relEN + #")\s+(?:is\s+\d{1,3}(?:\s|$|[.,!])|(?:lives|works|studies)\s+\S)"#),
        pref(.answerLength, #"i\s+(?:prefer|like|want|need)\s+(?:\p{L}+\s+)?(?:short|brief|concise|long|detailed|longer|shorter)\s+(?:answers|replies|responses|explanations)"#),
        pref(.answerLength, #"(?:please\s+)?(?:"# + standingEN + #"),?\s+(?:answer|reply|respond|keep\s+(?:it|your\s+answers))\s+(?:\p{L}+\s+)?(?:briefly|short|concisely|in\s+detail|in\s+bullet\s+points)"#),
        pref(.answerLength, #"(?:please\s+)?(?:answer|reply|respond)\s+(?:"# + standingEN + #")\s+(?:briefly|concisely|in\s+detail|in\s+bullet\s+points)"#),
        pref(.language, #"(?:please\s+)?(?:"# + standingEN + #"),?\s+(?:please\s+)?(?:answer|reply|respond|write|talk|speak)\s+(?:to\s+me\s+)?(?:only\s+)?in\s+\S"#),
        pref(.language, #"(?:please\s+)?(?:answer|reply|respond|write|talk|speak)\s+(?:to\s+me\s+)?(?:"# + standingEN + #")\s+(?:only\s+)?in\s+\S"#),
        pref(.language, #"my\s+preferred\s+language\s+is\s+\S"#),
        pref(.language, #"i\s+prefer\s+(?:answers\s+|replies\s+)?in\s+\S"#),
        pref(nil, #"(?:please\s+)?(?:"# + standingEN + #"),?\s+(?:please\s+)?(?:answer|reply|respond|write|explain|use|give|keep|avoid|talk|speak)\s+\S"#),
        pref(nil, #"(?:please\s+)?(?:answer|reply|respond|write|explain|use|talk|speak)\s+(?:to\s+me\s+)?(?:"# + standingEN + #")\s+\S"#),
        pref(.favorite, #"my\s+favou?rite\s+(?<k>\p{L}+(?:\s+\p{L}+)?)\s+(?:is|are)\s+\S"#),
        pref(nil, #"i\s+(?:really\s+|absolutely\s+)?(?:prefer|like|love|enjoy|hate|dislike|adore)\s+(?!it\b|this\b|that\b|these\b|those\b|you\b|your\b|how\b|what\b|when\b|the\s+way\b|to\s+(?:know|ask|see|hear|have|get)\b)\S"#),
        pref(nil, #"i\s+(?:don['’]?t|do\s+not)\s+like\s+(?!it\b|this\b|that\b|these\b|those\b|you\b|your\b|how\b|what\b|when\b|the\s+way\b)\S"#),
        pref(nil, iAm + #"\s+(?:really\s+|very\s+)?(?:interested\s+in|into|a\s+(?:big\s+|huge\s+)?fan\s+of)\s+\S"#),
        pref(nil, #"my\s+hobb(?:y\s+is|ies\s+are)\s+\S"#),
    ]

    /// Facts typed into the Memory screen as a label and a value.
    private static let labels: [Spec] = [
        me(.name, #"(?:my\s+)?(?:name|vorname)\s*[:=]\s*\S"#),
        me(.home, #"(?:home|home\s*town|city|wohnort|stadt)\s*[:=]\s*\S"#),
        me(.birthday, #"(?:birthday|date\s+of\s+birth|geburtstag|geburtsdatum)\s*[:=]\s*\S"#),
        work(.job, #"(?:job|profession|occupation|beruf)\s*[:=]\s*\S"#),
        work(.employer, #"(?:employer|company|arbeitgeber|firma)\s*[:=]\s*\S"#),
        pref(.language, #"(?:(?:preferred\s+)?language|(?:bevorzugte\s+)?sprache)\s*[:=]\s*\S"#),
    ]

    /// How a model words a fact when the app asks it what is worth
    /// remembering from a chat.
    private static let thirdPerson: [Spec] = [
        third(.aboutMe, .name, #"(?:the\s+)?user(?:['’]s\s+name\s+is|\s+is\s+(?:called|named))\s+\S"#),
        third(.aboutMe, .home, #"(?:the\s+)?user\s+(?:lives|is\s+based|resides)\s+(?:in|at|near)\s+\S"#),
        third(.aboutMe, .origin, #"(?:the\s+)?user\s+(?:is|comes)\s+from\s+\S"#),
        third(.work, .job, #"(?:the\s+)?user\s+(?:works\s+as|is\s+an?\s+(?:\p{L}+\s+){0,2}?(?:"# + jobsEN + #"))"#),
        third(.work, .employer, #"(?:the\s+)?user\s+works\s+(?:at|for)\s+\S"#),
        third(.aboutMe, .diet, #"(?:the\s+)?user\s+is\s+(?:a\s+)?(?:vegetarian|vegan)"#),
        third(.aboutMe, nil, #"(?:the\s+)?user\s+(?:is\s+allergic|has\s+an?\s+(?:\p{L}+\s+)?allergy|speaks|has\s+(?:a|an|one|two|three|\d+)\s)"#),
        third(.people, .relation, #"(?:the\s+)?user['’]s\s+(?<k>"# + relEN + #")(?:['’]s\s+name\s+is|\s+is\s+(?:called|named))\s+\S"#),
        third(.people, nil, #"(?:the\s+)?user['’]s\s+(?:"# + relEN + #")\s+\S"#),
        third(.preferences, nil, #"(?:the\s+)?user\s+(?:prefers|likes|loves|enjoys|dislikes|hates|wants)\s+\S"#),
        third(.aboutMe, .name, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+hei(?:ß|ss)t\s+\S"#),
        third(.aboutMe, .home, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+(?:wohnt|lebt)\s+(?:in|bei|auf|am|an)\s+\S"#),
        third(.aboutMe, .origin, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+(?:kommt|stammt)\s+aus\s+\S"#),
        third(.work, .job, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+arbeitet\s+als\s+\S"#),
        third(.work, .employer, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+arbeitet\s+(?:bei|für)\s+\S"#),
        third(.aboutMe, nil, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+(?:ist\s+(?:gegen\s+\S+\s+)?allerg|spricht|hat\s+(?:eine?n?|zwei|drei|\d+)\s)"#),
        third(.preferences, nil, #"(?:der\s+nutzer|die\s+nutzerin|der\s+benutzer|die\s+benutzerin)\s+(?:mag|bevorzugt|liebt|möchte|hasst)\s+\S"#),
    ]

    // MARK: French

    private static let relFR = #"fille|fils|femme|épouse|mari|époux|partenaire|copine|copain|compagne|compagnon|mère|maman|père|papa|frère|sœur|soeur|grand-mère|grand-père|meilleure?\s+amie?|amie?|patron(?:ne)?|chef(?:fe)?|collègue|chien(?:ne)?|chat(?:te)?|enfant|bébé"#
    private static let jobsFR = #"développeu(?:r|se)|ingénieure?|enseignante?|professeure?|infirmi(?:er|ère)|médecin|étudiante?|designer|avocate?|comptable|architecte|chercheu(?:r|se)|journaliste|artiste|musicien(?:ne)?|photographe|cuisini(?:er|ère)|retraitée?"#

    private static let french: [Spec] = [
        me(.name, #"je\s+m['’]appelle\s+\S"#),
        me(.name, #"mon\s+(?:pré)?nom\s+(?:est|c['’]est)\s+\S"#),
        pref(.callName, #"appelle[-\s]moi\s+\S"#),
        pref(.callName, #"tu\s+peux\s+m['’]appeler\s+\S"#),
        pref(.formality, #"(?:tu\s+peux\s+me\s+tutoyer|tutoie[-\s]moi|vouvoie[-\s]moi)"#),
        me(.birthday, #"je\s+suis\s+née?\s+(?:le\s+\d|en\s+\d{4})"#),
        me(.birthday, #"mon\s+anniversaire\s+(?:est|c['’]est)\s+\S"#),
        me(.birthplace, #"je\s+suis\s+née?\s+(?:à|a|en|au|aux)\s+\S"#),
        me(.age, #"j['’]ai\s+\d{1,3}\s+ans"#),
        me(.home, #"j['’]habite\s+(?:maintenant\s+)?(?:à|a|en|au|aux|dans|près|sur)\s+\S"#),
        me(.home, #"je\s+vis\s+(?:maintenant\s+)?(?:à|a|en|au|aux|dans|près)\s+\S"#),
        me(.home, #"j['’]ai\s+déménagé\s+(?:à|a|en|au|aux)\s+\S"#),
        me(.origin, #"je\s+viens\s+(?:de\s+|du\s+|des\s+|d['’])(?-i:\p{Lu})"#),
        me(.origin, #"je\s+suis\s+originaire\s+(?:de\s+|du\s+|des\s+|d['’])\S"#),
        work(.job, #"je\s+travaille\s+(?:comme|en\s+tant\s+qu['’e])\s*\S"#),
        work(.job, #"(?:mon\s+métier|ma\s+profession)\s+(?:est|c['’]est)\s+\S"#),
        work(.job, #"je\s+suis\s+(?:"# + jobsFR + #")(?:\s|$|[.,!])"#),
        work(.employer, #"je\s+travaille\s+(?:chez|pour)\s+\S"#),
        work(nil, #"je\s+travaille\s+(?:à|a|au|aux|dans|en|sur)\s+\S"#),
        work(.studies, #"j['’]étudie\s+\S"#),
        work(.studies, #"je\s+fais\s+des\s+études\s+\S"#),
        me(nil, #"je\s+suis\s+allergique\s+(?:à|a|au|aux)\s*\S"#),
        me(nil, #"j['’]ai\s+une\s+allergie"#),
        me(.diet, #"je\s+suis\s+(?:végétarien(?:ne)?|végétalien(?:ne)?|v[ée]gane?)"#),
        me(nil, #"je\s+ne\s+(?:mange|bois)\s+(?:pas|jamais)\s+\S"#),
        me(.nativeLanguage, #"ma\s+langue\s+maternelle\s+est\s+\S"#),
        me(nil, #"je\s+parle\s+(?!à\b|a\b|de\b|du\b|d['’]|avec\b|pour\b)\S"#),
        people(.relation, #"(?:mon|ma)\s+(?<k>"# + relFR + #")\s+s['’]appelle\s+\S"#),
        people(nil, #"j['’]ai\s+(?:un|une|deux|trois|quatre|cinq|\d+)\s+(?:\p{L}+\s+)?(?:filles?|fils|enfants?|frères?|sœurs?|soeurs?|chiens?|chats?|bébés?)(?:\s|$|[.,!])"#),
        pref(.answerLength, #"je\s+préf[èe]re\s+(?:les\s+|des\s+)?réponses\s+(?:courtes|brèves|concises|longues|détaillées)"#),
        pref(.language, #"réponds(?:-moi)?\s+toujours\s+en\s+\S"#),
        pref(nil, #"réponds(?:-moi)?\s+toujours\s+\S"#),
        pref(.favorite, #"(?:mon|ma)\s+(?<k>\p{L}+)\s+préférée?\s+(?:est|c['’]est)\s+\S"#),
        pref(nil, #"je\s+préf[èe]re\s+\S"#),
        pref(nil, #"j['’](?:aime|adore|déteste)\s+(?!ça\b|ca\b|cela\b|ta\b|ton\b|tes\b|quand\b|comment\b|bien\s+(?:ça|ta|ton|tes)\b)\S"#),
        pref(nil, #"je\s+n['’]aime\s+pas\s+(?!ça\b|ca\b|cela\b|ta\b|ton\b|tes\b|quand\b|comment\b)\S"#),
    ]

    // MARK: Spanish

    private static let relES = #"hija|hijo|esposa|mujer|esposo|marido|pareja|novia|novio|madre|mamá|padre|papá|hermano|hermana|abuela|abuelo|mejor\s+amig[oa]|amig[oa]|jef[ea]|colega|perr[oa]|gat[oa]|mascota|bebé|niñ[oa]"#
    private static let jobsES = #"desarrollador(?:a)?|programador(?:a)?|ingenier[oa]|profesor(?:a)?|maestr[oa]|enfermer[oa]|médic[oa]|estudiante|diseñador(?:a)?|abogad[oa]|contador(?:a)?|arquitect[oa]|investigador(?:a)?|periodista|artista|músic[oa]|fotógraf[oa]|cociner[oa]|jubilad[oa]"#

    private static let spanish: [Spec] = [
        me(.name, #"(?:yo\s+)?me\s+llamo\s+\S"#),
        me(.name, #"mi\s+nombre\s+es\s+\S"#),
        pref(.callName, #"ll[aá]mame\s+\S"#),
        pref(.callName, #"puedes\s+llamarme\s+\S"#),
        pref(.formality, #"(?:puedes\s+tutearme|tutéame|háblame\s+de\s+(?:tú|usted))"#),
        me(.birthday, #"(?:yo\s+)?nací\s+(?:el\s+\d|en\s+\d{4})"#),
        me(.birthday, #"mi\s+cumpleaños\s+es\s+\S"#),
        me(.birthplace, #"(?:yo\s+)?nací\s+en\s+\S"#),
        me(.age, #"(?:yo\s+)?tengo\s+\d{1,3}\s+años"#),
        me(.home, #"(?:yo\s+)?vivo\s+(?:ahora\s+)?(?:en|cerca)\s+\S"#),
        me(.home, #"me\s+(?:he\s+mudado|mudé)\s+a\s+\S"#),
        me(.origin, #"(?:yo\s+)?(?:soy|vengo)\s+de\s+(?-i:\p{Lu})"#),
        work(.job, #"(?:yo\s+)?trabajo\s+(?:como|de)\s+\S"#),
        work(.job, #"mi\s+(?:trabajo|profesión)\s+es\s+\S"#),
        work(.job, #"(?:yo\s+)?soy\s+(?:"# + jobsES + #")(?:\s|$|[.,!])"#),
        work(.employer, #"(?:yo\s+)?trabajo\s+(?:en|para)\s+\S"#),
        work(.studies, #"(?:yo\s+)?estudio\s+\S"#),
        me(nil, #"(?:yo\s+)?soy\s+alérgic[oa]\s+(?:a|al)\s*\S"#),
        me(nil, #"(?:yo\s+)?tengo\s+alergia"#),
        me(.diet, #"(?:yo\s+)?soy\s+(?:vegetarian[oa]|vegan[oa])"#),
        me(nil, #"(?:yo\s+)?no\s+(?:como|bebo|tomo)\s+\S"#),
        me(.nativeLanguage, #"mi\s+lengua\s+materna\s+es\s+\S"#),
        me(nil, #"(?:yo\s+)?hablo\s+(?!con\b|de\b|del\b|por\b|para\b|a\b)\S"#),
        people(.relation, #"mi\s+(?<k>"# + relES + #")\s+se\s+llama\s+\S"#),
        people(nil, #"(?:yo\s+)?tengo\s+(?:un|una|dos|tres|cuatro|cinco|\d+)\s+(?:\p{L}+\s+)?(?:hij[oa]s?|hermanos?|hermanas?|perr[oa]s?|gat[oa]s?|mascotas?|niñ[oa]s?|bebés?)(?:\s|$|[.,!])"#),
        pref(.answerLength, #"prefiero\s+(?:las\s+)?respuestas\s+(?:cortas|breves|concisas|largas|detalladas)"#),
        pref(.language, #"resp[oó]nde(?:me)?\s+siempre\s+en\s+\S"#),
        pref(nil, #"resp[oó]nde(?:me)?\s+siempre\s+\S"#),
        pref(.favorite, #"mi\s+(?<k>\p{L}+)\s+favorit[oa]\s+es\s+\S"#),
        pref(nil, #"(?:yo\s+)?prefiero\s+\S"#),
        pref(nil, #"(?:a\s+mí\s+)?me\s+(?:gustan?|encantan?)\s+(?!eso\b|esto\b|tu\b|tus\b|cómo\b|como\b|cuando\b)\S"#),
        pref(nil, #"no\s+me\s+gustan?\s+(?!eso\b|esto\b|tu\b|tus\b|cómo\b|como\b|cuando\b)\S"#),
        pref(nil, #"(?:yo\s+)?odio\s+\S"#),
    ]

    // MARK: Italian

    private static let relIT = #"figlia|figlio|moglie|marito|compagn[oa]|partner|fidanzat[oa]|ragazz[oa]|madre|mamma|padre|papà|fratello|sorella|nonna|nonno|migliore\s+amic[oa]|amic[oa]|capo|collega|cane|gatt[oa]|bambin[oa]"#
    private static let jobsIT = #"sviluppa(?:tore|trice)|programma(?:tore|trice)|ingegnere|insegnante|infermier[ea]|medico|student(?:e|essa)|designer|avvocat[oa]|commercialista|architetto|ricerca(?:tore|trice)|giornalista|artista|musicista|fotograf[oa]|cuoc[oa]|pensionat[oa]"#

    private static let italian: [Spec] = [
        me(.name, #"(?:io\s+)?mi\s+chiamo\s+\S"#),
        me(.name, #"il\s+mio\s+nome\s+è\s+\S"#),
        pref(.callName, #"chiamami\s+\S"#),
        pref(.callName, #"puoi\s+chiamarmi\s+\S"#),
        pref(.formality, #"(?:puoi\s+darmi\s+del\s+tu|dammi\s+del\s+(?:tu|lei))"#),
        me(.birthday, #"(?:io\s+)?sono\s+nat[oa]\s+(?:il\s+\d|nel\s+\d{4})"#),
        me(.birthday, #"il\s+mio\s+compleanno\s+è\s+\S"#),
        me(.birthplace, #"(?:io\s+)?sono\s+nat[oa]\s+(?:a|ad|in)\s+\S"#),
        me(.age, #"(?:io\s+)?ho\s+\d{1,3}\s+anni"#),
        me(.home, #"(?:io\s+)?(?:vivo|abito)\s+(?:ora\s+|adesso\s+)?(?:a|ad|in|vicino)\s+\S"#),
        me(.home, #"mi\s+sono\s+trasferit[oa]\s+(?:a|ad|in)\s+\S"#),
        me(.origin, #"(?:io\s+)?vengo\s+d(?:a|al|alla|allo|all['’]|ai|agli|alle)\s*(?-i:\p{Lu})"#),
        me(.origin, #"(?:io\s+)?sono\s+(?:originari[oa]\s+)?di\s+(?-i:\p{Lu})"#),
        work(.job, #"(?:io\s+)?lavoro\s+come\s+\S"#),
        work(.job, #"(?:il\s+mio\s+lavoro|la\s+mia\s+professione)\s+è\s+\S"#),
        work(.job, #"(?:io\s+)?sono\s+(?:un\s+|una\s+|un['’])?(?:"# + jobsIT + #")(?:\s|$|[.,!])"#),
        work(.employer, #"(?:io\s+)?lavoro\s+(?:per|presso|alla|al)\s+\S"#),
        work(nil, #"(?:io\s+)?lavoro\s+(?:in|da\s+casa|nel|nella)\s*\S*"#),
        work(.studies, #"(?:io\s+)?studio\s+\S"#),
        me(nil, #"(?:io\s+)?sono\s+allergic[oa]\s+a\S*\s*\S"#),
        me(nil, #"(?:io\s+)?ho\s+un['’]?\s*allergia"#),
        me(.diet, #"(?:io\s+)?sono\s+(?:vegetarian[oa]|vegan[oa])"#),
        me(nil, #"(?:io\s+)?non\s+(?:mangio|bevo)\s+\S"#),
        me(.nativeLanguage, #"la\s+mia\s+lingua\s+madre\s+è\s+\S"#),
        me(nil, #"(?:io\s+)?parlo\s+(?!con\b|di\b|del\b|da\b|per\b|a\b)\S"#),
        people(.relation, #"(?:il\s+mio|la\s+mia|mi[oa])\s+(?<k>"# + relIT + #")\s+si\s+chiama\s+\S"#),
        people(nil, #"(?:io\s+)?ho\s+(?:un|una|uno|due|tre|quattro|cinque|\d+)\s+(?:\p{L}+\s+)?(?:figli[ae]?|figli[oa]|fratell[oi]|sorell[ae]|can[ei]|gatt[oi]|bambin[oi])(?:\s|$|[.,!])"#),
        pref(.answerLength, #"preferisco\s+(?:le\s+)?risposte\s+(?:brevi|corte|concise|lunghe|dettagliate)"#),
        pref(.language, #"rispondi(?:mi)?\s+sempre\s+in\s+\S"#),
        pref(nil, #"rispondi(?:mi)?\s+sempre\s+\S"#),
        pref(.favorite, #"(?:il\s+mio|la\s+mia)\s+(?<k>\p{L}+)\s+preferit[oa]\s+è\s+\S"#),
        pref(nil, #"(?:io\s+)?preferisco\s+\S"#),
        pref(nil, #"(?:a\s+me\s+)?mi\s+piac(?:e|ciono)\s+(?!questo\b|quello\b|come\b|quando\b|il\s+tuo\b|la\s+tua\b)\S"#),
        pref(nil, #"non\s+mi\s+piac(?:e|ciono)\s+(?!questo\b|quello\b|come\b|quando\b)\S"#),
        pref(nil, #"(?:io\s+)?(?:amo|adoro|odio)\s+\S"#),
    ]

    // MARK: Portuguese

    private static let relPT = #"filha|filho|esposa|mulher|esposo|marido|parceir[oa]|namorad[oa]|noiv[oa]|mãe|mamãe|pai|papai|irmão|irmã|avó|avô|melhor\s+amig[oa]|amig[oa]|chefe|colega|cachorr[oa]|cão|gat[oa]|bebê|criança"#
    private static let jobsPT = #"desenvolvedor(?:a)?|programador(?:a)?|engenheir[oa]|professor(?:a)?|enfermeir[oa]|médic[oa]|estudante|designer|advogad[oa]|contador(?:a)?|arquitet[oa]|pesquisador(?:a)?|jornalista|artista|músic[oa]|fotógraf[oa]|cozinheir[oa]|aposentad[oa]"#

    private static let portuguese: [Spec] = [
        me(.name, #"(?:eu\s+)?me\s+chamo\s+\S"#),
        me(.name, #"chamo-me\s+\S"#),
        me(.name, #"(?:o\s+)?meu\s+nome\s+é\s+\S"#),
        pref(.callName, #"(?:pode\s+)?me\s+cham(?:e|ar)\s+de\s+\S"#),
        me(.birthday, #"(?:eu\s+)?nasci\s+(?:em\s+\d|no\s+dia\s+\d|dia\s+\d)"#),
        me(.birthday, #"(?:o\s+)?meu\s+aniversário\s+é\s+\S"#),
        me(.birthplace, #"(?:eu\s+)?nasci\s+(?:em|no|na)\s+\S"#),
        me(.age, #"(?:eu\s+)?tenho\s+\d{1,3}\s+anos"#),
        me(.home, #"(?:eu\s+)?(?:moro|vivo)\s+(?:agora\s+)?(?:em|no|na|nos|nas|perto)\s+\S"#),
        me(.home, #"(?:eu\s+)?me\s+mudei\s+para\s+\S"#),
        me(.origin, #"(?:eu\s+)?(?:sou|venho)\s+d[eoa]s?\s+(?-i:\p{Lu})"#),
        work(.job, #"(?:eu\s+)?trabalho\s+como\s+\S"#),
        work(.job, #"(?:a\s+)?minha\s+profissão\s+é\s+\S"#),
        work(.job, #"(?:eu\s+)?sou\s+(?:"# + jobsPT + #")(?:\s|$|[.,!])"#),
        work(.employer, #"(?:eu\s+)?trabalho\s+(?:na|no|em|para|pra)\s+\S"#),
        work(.studies, #"(?:eu\s+)?estudo\s+\S"#),
        me(nil, #"(?:eu\s+)?sou\s+alérgic[oa]\s+(?:a|ao|à|aos|às)\s*\S"#),
        me(nil, #"(?:eu\s+)?tenho\s+alergia"#),
        me(.diet, #"(?:eu\s+)?sou\s+(?:vegetarian[oa]|vegan[oa])"#),
        me(nil, #"(?:eu\s+)?não\s+(?:como|bebo)\s+\S"#),
        me(.nativeLanguage, #"(?:a\s+)?minha\s+língua\s+materna\s+é\s+\S"#),
        me(nil, #"(?:eu\s+)?falo\s+(?!com\b|de\b|do\b|da\b|sobre\b|por\b|para\b|a\b)\S"#),
        people(.relation, #"(?:o\s+meu|a\s+minha|meu|minha)\s+(?<k>"# + relPT + #")\s+(?:se\s+chama|chama-se)\s+\S"#),
        people(nil, #"(?:eu\s+)?tenho\s+(?:um|uma|dois|duas|três|quatro|cinco|\d+)\s+(?:\p{L}+\s+)?(?:filh[oa]s?|irmãos?|irmãs?|cachorr[oa]s?|cães|gat[oa]s?|crianças?|bebês?)(?:\s|$|[.,!])"#),
        pref(.answerLength, #"(?:eu\s+)?prefiro\s+respostas\s+(?:curtas|breves|concisas|longas|detalhadas)"#),
        pref(.language, #"(?:me\s+)?responda(?:-me)?\s+sempre\s+em\s+\S"#),
        pref(nil, #"(?:me\s+)?responda(?:-me)?\s+sempre\s+\S"#),
        pref(.favorite, #"(?:o\s+meu|a\s+minha|meu|minha)\s+(?<k>\p{L}+)\s+favorit[oa]\s+é\s+\S"#),
        pref(nil, #"(?:eu\s+)?prefiro\s+\S"#),
        pref(nil, #"(?:eu\s+)?(?:gosto|adoro|amo|odeio)\s+(?:muito\s+)?(?:de\s+|d[oa]s?\s+)?(?!isso\b|disso\b|como\b|quando\b|você\b)\S"#),
        pref(nil, #"(?:eu\s+)?não\s+gosto\s+d(?!isso\b)\S"#),
    ]

    // MARK: Russian

    private static let relRU = #"дочь|дочку|сына|жену|мужа|девушку|парня|маму|мать|папу|отца|брата|сестру|бабушку|дедушку|лучшего\s+друга|лучшую\s+подругу|друга|подругу|начальника|начальницу|коллегу|собаку|пса|кота|кошку|реб[её]нка|малыша"#

    private static let russian: [Spec] = [
        me(.name, #"меня\s+зовут\s+\S"#),
        me(.name, #"мо[её]\s+имя\s+\S"#),
        pref(.callName, #"(?:называй|зови)\s+меня\s+\S"#),
        pref(.formality, #"(?:можно\s+на\s+ты|давай\s+на\s+ты|обращайся\s+ко\s+мне\s+на\s+(?:ты|вы))"#),
        me(.birthday, #"я\s+родил(?:ся|ась)\s+\d"#),
        me(.birthday, #"(?:мой\s+день\s+рождения|у\s+меня\s+день\s+рождения)\s+\S"#),
        me(.birthplace, #"я\s+родил(?:ся|ась)\s+(?:в|во|на)\s+(?!\d)\S"#),
        me(.age, #"мне\s+\d{1,3}\s+(?:год|года|лет)"#),
        me(.home, #"я\s+(?:сейчас\s+|теперь\s+)?жив[уё]\s+(?:в|во|на|под|около|рядом)\s+\S"#),
        me(.home, #"я\s+переехал[а]?\s+(?:в|во|на)\s+\S"#),
        me(.origin, #"я\s+(?:родом\s+)?из\s+(?-i:\p{Lu})"#),
        work(.employer, #"я\s+работаю\s+(?:в|во|на)\s+\S"#),
        work(.job, #"я\s+работаю\s+\p{L}+(?:ом|ем|ём|ой|ей|ою|ицей|цей)(?:\s|$|[.,!])"#),
        work(.job, #"(?:по\s+профессии\s+я|я\s+по\s+профессии|моя\s+профессия)\s+\S"#),
        work(.studies, #"я\s+(?:учусь\s+(?:в|на)|изучаю)\s+\S"#),
        me(nil, #"у\s+меня\s+аллергия\s+на\s+\S"#),
        me(nil, #"я\s+аллергик"#),
        me(.diet, #"я\s+(?:вегетариан(?:ец|ка)|веган(?:ка)?)"#),
        me(nil, #"я\s+не\s+(?:ем|пью)\s+\S"#),
        me(.nativeLanguage, #"мой\s+родной\s+язык\s+\S"#),
        me(nil, #"я\s+говорю\s+(?:на\s+|по-)\S"#),
        people(.relation, #"мо(?:ю|его|й|я|ё|е)\s+(?<k>"# + relRU + #")\s+зовут\s+\S"#),
        people(nil, #"у\s+меня\s+(?:есть\s+)?(?:\S+\s+)?(?:дочь|дочка|дочери|сын|сына|сыновья|брат|сестра|собака|п[её]с|кот|кошка|реб[её]нок|дети|детей)(?:\s|$|[.,!])"#),
        pref(.answerLength, #"(?:я\s+)?(?:предпочитаю|люблю)\s+(?:короткие|краткие|длинные|подробные)\s+ответы"#),
        pref(.answerLength, #"(?:всегда\s+отвечай|отвечай\s+(?:мне\s+)?всегда)\s+(?:мне\s+)?(?:кратко|коротко|подробно)"#),
        pref(.language, #"(?:всегда\s+отвечай|отвечай\s+(?:мне\s+)?всегда)\s+(?:мне\s+)?(?:на\s+|по-)\S"#),
        pref(nil, #"(?:всегда\s+отвечай|отвечай\s+(?:мне\s+)?всегда)\s+\S"#),
        pref(.favorite, #"мо[йяёеи]\s+любим(?:ый|ая|ое|ые)\s+(?<k>\p{L}+)\s+\S"#),
        pref(nil, #"я\s+(?:очень\s+)?(?:предпочитаю|люблю|обожаю|ненавижу)\s+(?!это\b|этот\b|тебя\b|когда\b|как\b)\S"#),
        pref(nil, #"я\s+не\s+люблю\s+(?!это\b|когда\b|как\b)\S"#),
        pref(nil, #"мне\s+(?:не\s+)?нрав(?:ится|ятся)\s+(?!это\b|как\b|когда\b)\S"#),
    ]

    // MARK: Ukrainian

    private static let relUK = #"доньку|дочку|сина|дружину|жінку|чоловіка|дівчину|хлопця|маму|матір|тата|батька|брата|сестру|бабусю|дідуся|найкращого\s+друга|найкращу\s+подругу|друга|подругу|начальника|начальницю|колегу|собаку|пса|кота|кішку|дитину"#

    private static let ukrainian: [Spec] = [
        me(.name, #"мене\s+звати\s+\S"#),
        me(.name, #"мо[єе]\s+ім['’ʼ]я\s+\S"#),
        pref(.callName, #"(?:називай|клич)\s+мене\s+\S"#),
        pref(.formality, #"(?:можна\s+на\s+ти|давай\s+на\s+ти|звертайся\s+до\s+мене\s+на\s+(?:ти|ви))"#),
        me(.birthday, #"я\s+народи(?:вся|лася|лась)\s+\d"#),
        me(.birthday, #"(?:мій\s+день\s+народження|у\s+мене\s+день\s+народження)\s+\S"#),
        me(.birthplace, #"я\s+народи(?:вся|лася|лась)\s+(?:в|у|на)\s+(?!\d)\S"#),
        me(.age, #"мені\s+\d{1,3}\s+(?:рік|роки|років)"#),
        me(.home, #"я\s+(?:зараз\s+|тепер\s+)?(?:живу|мешкаю)\s+(?:в|у|на|під|біля)\s+\S"#),
        me(.home, #"я\s+переїха(?:в|ла)\s+(?:в|у|до|на)\s+\S"#),
        me(.origin, #"я\s+(?:родом\s+)?(?:з|із)\s+(?-i:\p{Lu})"#),
        work(.employer, #"я\s+працюю\s+(?:в|у|на)\s+\S"#),
        work(.job, #"я\s+працюю\s+\p{L}+(?:ом|ем|єм|ою|ею|єю)(?:\s|$|[.,!])"#),
        work(.job, #"(?:за\s+професією\s+я|я\s+за\s+професією|моя\s+професія)\s+\S"#),
        work(.studies, #"я\s+(?:(?:навчаюся|навчаюсь|вчуся)\s+(?:в|у|на)|вивчаю)\s+\S"#),
        me(nil, #"у\s+мене\s+алергія\s+на\s+\S"#),
        me(nil, #"я\s+алергік"#),
        me(.diet, #"я\s+(?:вегетаріан(?:ець|ка)|веган(?:ка)?)"#),
        me(nil, #"я\s+не\s+(?:їм|п['’ʼ]ю)\s+\S"#),
        me(.nativeLanguage, #"моя\s+рідна\s+мова\s+\S"#),
        me(nil, #"я\s+(?:розмовляю|говорю)\s+(?!з\b|із\b|про\b|до\b|за\b)\S"#),
        people(.relation, #"мо(?:ю|го|й|я|є|е)\s+(?<k>"# + relUK + #")\s+звати\s+\S"#),
        people(nil, #"у\s+мене\s+(?:є\s+)?(?:\S+\s+)?(?:донька|дочка|доньки|син|сини|брат|сестра|собака|пес|кіт|кішка|дитина|діти|дітей)(?:\s|$|[.,!])"#),
        pref(.answerLength, #"(?:я\s+)?(?:віддаю\s+перевагу|люблю)\s+(?:коротк|стисл|довг|детальн)\S*\s+відповід"#),
        pref(.answerLength, #"(?:завжди\s+відповідай|відповідай\s+(?:мені\s+)?завжди)\s+(?:мені\s+)?(?:коротко|стисло|детально)"#),
        pref(.language, #"(?:завжди\s+відповідай|відповідай\s+(?:мені\s+)?завжди)\s+(?:мені\s+)?\S+ою(?:\s|$|[.,!])"#),
        pref(nil, #"(?:завжди\s+відповідай|відповідай\s+(?:мені\s+)?завжди)\s+\S"#),
        pref(nil, #"я\s+(?:дуже\s+)?(?:віддаю\s+перевагу|люблю|обожнюю|ненавиджу)\s+(?!це\b|тебе\b|коли\b|як\b)\S"#),
        pref(nil, #"я\s+не\s+люблю\s+(?!це\b|коли\b|як\b)\S"#),
        pref(nil, #"мені\s+(?:не\s+)?подоба(?:є|ю)ться\s+(?!це\b|як\b|коли\b)\S"#),
    ]

    // MARK: Greek

    private static let relEL = #"κόρη|γιος|γυναίκα|σύζυγος|άντρας|άνδρας|σύντροφος|κοπέλα|μητέρα|μαμά|πατέρας|μπαμπάς|αδελφός|αδερφός|αδελφή|αδερφή|γιαγιά|παππούς|φίλος|φίλη|αφεντικό|σκύλος|σκυλί|γάτα|γάτος|παιδί|μωρό"#

    private static let greek: [Spec] = [
        me(.name, #"με\s+λένε\s+\S"#),
        me(.name, #"ονομάζομαι\s+\S"#),
        me(.name, #"το\s+όνομ[αά]\s+μου\s+είναι\s+\S"#),
        pref(.callName, #"(?:να\s+με\s+λες|φώναζέ\s+με|λέγε\s+με)\s+\S"#),
        me(.birthday, #"γεννήθηκα\s+(?:στις\s+\d|την\s+\d|το\s+\d{4})"#),
        me(.birthday, #"τα\s+γενέθλιά\s+μου\s+είναι\s+\S"#),
        me(.birthplace, #"γεννήθηκα\s+σ(?:την|τον|το|τη|τους|τις|τα|ε)\s+\S"#),
        me(.age, #"είμαι\s+\d{1,3}\s+(?:χρονών|χρόνων|ετών)"#),
        me(.home, #"(?:εγώ\s+)?(?:μένω|ζω|κατοικώ)\s+(?:τώρα\s+)?(?:στην|στον|στο|στη|στους|στις|στα|σε|κοντά)\s+\S"#),
        me(.home, #"μετακόμισα\s+σ(?:την|τον|το|τη|τους|τις|τα|ε)\s+\S"#),
        me(.origin, #"(?:είμαι|κατάγομαι)\s+από\s+(?:τ\S+\s+)?(?-i:\p{Lu})"#),
        work(.job, #"(?:εγώ\s+)?(?:δουλεύω|εργάζομαι)\s+(?:ως|σαν)\s+\S"#),
        work(.job, #"το\s+επάγγελμ[αά]\s+μου\s+είναι\s+\S"#),
        work(.employer, #"(?:εγώ\s+)?(?:δουλεύω|εργάζομαι)\s+(?:στην|στον|στο|στη|στους|στις|στα|σε|για)\s+\S"#),
        work(.studies, #"σπουδάζω\s+\S"#),
        me(nil, #"είμαι\s+αλλεργικ(?:ός|ή)\s+σ\S*\s*\S"#),
        me(nil, #"έχω\s+αλλεργία"#),
        me(.diet, #"είμαι\s+(?:χορτοφάγος|vegan|βίγκαν)"#),
        me(nil, #"δεν\s+(?:τρώω|πίνω)\s+\S"#),
        me(.nativeLanguage, #"η\s+μητρική\s+μου\s+γλώσσα\s+είναι\s+\S"#),
        me(nil, #"μιλ(?:άω|ώ)\s+(?!με\b|για\b|σε\b|στ)\S"#),
        people(.relation, #"(?:η|ο|το)\s+(?<k>"# + relEL + #")\s+μου\s+(?:λέγεται|ονομάζεται)\s+\S"#),
        people(nil, #"έχω\s+(?:έναν?|μία|μια|δύο|δυο|τρία|τρεις|τέσσερα|\d+)\s+(?:\p{L}+\s+)?(?:κόρ(?:η|ες)|γιο(?:υς)?|παιδ(?:ί|ιά)|αδ[εέ]λφ\S+|αδ[εέ]ρφ\S+|σκύλο(?:υς)?|σκυλ(?:ί|ιά)|γάτ(?:α|ες|ο))(?:\s|$|[.,!])"#),
        pref(.answerLength, #"προτιμ(?:ώ|άω)\s+(?:τις\s+)?(?:σύντομες|μικρές|αναλυτικές|μεγάλες|λεπτομερείς)\s+απαντήσεις"#),
        pref(.language, #"(?:πάντα\s+να\s+(?:μου\s+)?απαντάς|(?:να\s+)?(?:μου\s+)?απάντα(?:\s+μου)?\s+πάντα)\s+σ(?:τα|ε)\s+\S"#),
        pref(nil, #"(?:πάντα\s+να\s+(?:μου\s+)?απαντάς|(?:να\s+)?(?:μου\s+)?απάντα(?:\s+μου)?\s+πάντα)\s+\S"#),
        pref(nil, #"προτιμ(?:ώ|άω)\s+\S"#),
        pref(nil, #"μ(?:ου\s+|['’])αρέσ(?:ει|ουν)\s+(?!αυτό\b|πώς\b|όταν\b)\S"#),
        pref(nil, #"δεν\s+μ(?:ου\s+|['’])αρέσ(?:ει|ουν)\s+(?!αυτό\b|πώς\b|όταν\b)\S"#),
        pref(nil, #"(?:αγαπώ|λατρεύω|μισώ)\s+\S"#),
    ]

    // MARK: Japanese

    /// A sentence about someone else. Japanese and Korean leave "I" out, so
    /// the patterns below cannot ask for it; they ask that nobody else is
    /// named as the subject instead.
    private static let notOthersJA = #"(?!彼|彼女|あの|その|この|これ|それ|あれ|友達|友人|.{1,12}(?:さん|君|くん|ちゃん|氏)[はがも])"#
    private static let selfJA = #"(?:(?:私|僕|俺|わたし|ぼく|あたし)(?:は|の)?、?)?"#
    private static let relJA = #"娘|息子|妻|夫|母|父|兄|弟|姉|妹|祖母|祖父|犬|猫|彼女|彼氏|子供|子ども|友達|親友|上司|ペット"#

    private static let japanese: [Spec] = [
        me(.name, #"(?:私|僕|俺|わたし|ぼく)の名前は.+"#),
        me(.name, #"(?:私|僕|俺|わたし|ぼく)は.+(?:と申します|といいます|と言います)"#),
        pref(.callName, #".+と呼んで(?:ください|ね|くれ)?"#),
        me(.birthday, selfJA + #"(?:の)?誕生日は.+"#),
        me(.age, notOthersJA + selfJA + #"\d{1,3}歳です"#),
        me(.home, notOthersJA + selfJA + #".+に住んでい(?:ます|る)"#),
        me(.home, notOthersJA + selfJA + #".+に引っ越しました"#),
        me(.origin, notOthersJA + selfJA + #".+(?:の)?出身です"#),
        work(.job, notOthersJA + selfJA + #".+として働いてい(?:ます|る)"#),
        work(.job, selfJA + #"(?:の)?(?:仕事|職業)は.+"#),
        work(.employer, notOthersJA + selfJA + #".+(?:に勤めてい(?:ます|る)|で働いてい(?:ます|る))"#),
        work(.studies, notOthersJA + selfJA + #".+を(?:勉強|専攻)してい(?:ます|る)"#),
        me(nil, notOthersJA + selfJA + #".+アレルギー(?:です|があります|がある|持ちです)"#),
        me(.diet, notOthersJA + selfJA + #"(?:ベジタリアン|ヴィーガン|ビーガン|菜食主義者?)です"#),
        people(.relation, #"(?:私の|僕の|俺の|うちの)?(?<k>"# + relJA + #")(?:の名前)?は.+(?:です|といいます|と言います|という名前です)"#),
        pref(.answerLength, #"(?:短い|簡潔な|詳しい|長い)(?:答え|回答|返事|説明)が(?:好き|いい|良い|欲しい|ほしい)"#),
        pref(.language, #"(?:いつも|常に|これから(?:は)?)、?.*語で(?:答えて|返事して|話して|書いて)"#),
        pref(nil, #"(?:いつも|常に|これから(?:は)?)、?.+(?:答えて|返事して|話して|書いて|説明して)(?:ください|ね)?"#),
        pref(nil, notOthersJA + selfJA + #".+が(?:大好き|好き|嫌い|苦手)(?:です|だ)?"#),
    ]

    // MARK: Korean

    private static let notOthersKO = #"(?!그는|그녀|그 사람|친구는|친구가|.{1,12}(?:씨|님)(?:은|는|이|가))"#
    private static let selfKO = #"(?:(?:저는|나는|전|난|제가|내가)\s*)?"#
    private static let relKO = #"딸|아들|아내|남편|엄마|아빠|어머니|아버지|형|오빠|누나|언니|동생|할머니|할아버지|강아지|고양이|여자친구|남자친구|친구|상사|아이|아기"#

    private static let korean: [Spec] = [
        me(.name, #"(?:제|내)\s*이름은\s*\S"#),
        me(.name, #"(?:저는|나는|전|난)\s*\S+(?:이)?라고\s*(?:합니다|해요|해)"#),
        pref(.callName, #"\S+(?:이)?라고\s*불러\s*(?:줘|주세요)"#),
        me(.birthday, #"(?:제|내)\s*생일은\s*\S"#),
        me(.age, notOthersKO + selfKO + #"\d{1,3}\s*살(?:이에요|입니다|이야)"#),
        me(.home, notOthersKO + selfKO + #"\S+에\s*(?:살아요|삽니다|살고\s*있어요|살고\s*있습니다|살아|산다)"#),
        me(.home, notOthersKO + selfKO + #"\S+(?:으로|로)\s*이사했(?:어요|습니다|어)"#),
        me(.origin, notOthersKO + selfKO + #"\S+\s*출신(?:이에요|입니다|이야)"#),
        work(.job, notOthersKO + selfKO + #"\S+(?:으로|로)\s*일(?:해요|합니다|하고\s*있어요|하고\s*있습니다|해)"#),
        work(.job, #"(?:제|내)\s*직업은\s*\S"#),
        work(.employer, notOthersKO + selfKO + #"\S+에서\s*일(?:해요|합니다|하고\s*있어요|하고\s*있습니다|해)"#),
        work(.studies, notOthersKO + selfKO + #"\S+(?:을|를)\s*(?:공부|전공)(?:해요|합니다|하고\s*있어요|하고\s*있습니다|해)"#),
        me(nil, notOthersKO + selfKO + #"\S+\s*알레르기(?:가\s*있(?:어요|습니다|어)|예요|입니다)"#),
        me(.diet, notOthersKO + selfKO + #"(?:채식주의자|비건)(?:예요|입니다|야|이에요)"#),
        people(.relation, #"(?:제|내|우리)\s*(?<k>"# + relKO + #")\s*이름은\s*\S"#),
        pref(.answerLength, #"(?:짧은|간결한|자세한|긴)\s*(?:답변|대답|설명)(?:을|이)\s*(?:좋아|선호|원해|좋)"#),
        pref(.language, #"(?:항상|앞으로(?:는)?)\s*\S+(?:어|말)로\s*(?:대답|답변|말)해"#),
        pref(nil, #"(?:항상|앞으로(?:는)?)\s*.+(?:대답|답변|설명|말)해\s*(?:줘|주세요)?"#),
        pref(nil, notOthersKO + selfKO + #"\S+(?:을|를)\s*(?:정말\s*|아주\s*)?(?:좋아해요|좋아합니다|좋아해|싫어해요|싫어합니다|싫어해|선호해요|선호합니다)"#),
    ]

    // MARK: Chinese (Simplified, Traditional, Cantonese)

    private static let relZH = #"女儿|女兒|儿子|兒子|老婆|妻子|太太|老公|丈夫|先生|妈妈|媽媽|爸爸|哥哥|弟弟|姐姐|妹妹|奶奶|爷爷|爺爺|狗|猫|貓|女朋友|男朋友|女友|男友|朋友|老板|老闆|主管|上司|孩子|小孩|外婆|外公|阿嬤|阿公|仔|囡"#

    private static let chinese: [Spec] = [
        me(.name, #"我(?:的名字)?(?:叫|名叫)\S"#),
        me(.name, #"我的名字(?:是|係)\S"#),
        me(.name, #"我姓\S"#),
        pref(.callName, #"(?:请|請)?(?:叫我|称呼我|稱呼我)\S"#),
        me(.birthday, #"我的?生日(?:是|係|在|喺)\S"#),
        me(.age, #"我(?:今年)?\d{1,3}(?:岁|歲)"#),
        me(.home, #"我(?:现在|現在|目前|而家)?(?:住在|住喺|居住在)\S"#),
        me(.home, #"我(?:搬到|搬去|搬咗去)了?\S"#),
        me(.origin, #"我(?:来自|來自)\S"#),
        me(.origin, #"我(?:是|係)(?!一|个|個|好|坏|壞|那|这|這|男|女|大|老|新|别|別|外)\S{1,10}人(?:$|[。，,！!])"#),
        me(.origin, #"我的?(?:老家|家乡|家鄉|鄉下)(?:在|是|係|喺)\S"#),
        work(.job, #"我(?:是|係)(?:一名|一位)\S"#),
        work(.job, #"我的?(?:工作|职业|職業)(?:是|係)\S"#),
        work(.job, #"我(?:(?:当|當)\S{1,12}|(?:是|係)做\S{1,12}的)(?:$|[。，,！!])"#),
        work(.employer, #"我(?:在|喺)\S+(?:工作|上班|返工|做嘢)"#),
        work(.studies, #"我(?:在|喺)?(?:学|學|读|讀|修)\S"#),
        me(nil, #"我(?:对|對)\S+(?:过敏|過敏|敏感)"#),
        me(.diet, #"我(?:是|係)?(?:吃素|吃全素|吃蛋奶素|茹素|食素|素食者|素食主义者|素食主義者|纯素|純素)"#),
        me(nil, #"我(?:不|唔)(?:吃|食|喝|飲|饮)\S"#),
        me(.nativeLanguage, #"我的?母(?:语|語)(?:是|係)\S"#),
        me(nil, #"我(?:会说|會說|会讲|會講|識講|讲|講|说|說)\S+(?:文|语|語|話|话)"#),
        people(.relation, #"我(?:的|個|个)?(?<k>"# + relZH + #")(?:的名字)?(?:叫|名叫|是|係)\S"#),
        people(nil, #"我有(?:一|两|兩|二|三|四|五|\d+)(?:个|個|只|隻|条|條|位)(?:女儿|女兒|儿子|兒子|孩子|小孩|哥哥|弟弟|姐姐|妹妹|狗|猫|貓|仔|囡)"#),
        pref(.answerLength, #"我(?:喜欢|喜歡|想要|鍾意|钟意|需要|偏好)?\S{0,4}(?:简短|簡短|简洁|簡潔|详细|詳細)(?:的|嘅)?(?:回答|答案|解释|解釋|说明|說明)"#),
        pref(.language, #"(?:请|請)?(?:以后|以後|今后|今後|总是|總是|一直|永远|永遠)\S*用\S+(?:文|语|語|話|话)(?:回答|回覆|回复|答我|同我講|跟我说|跟我說)"#),
        pref(nil, #"(?:请|請)?(?:以后|以後|今后|今後|总是|總是|一直|永远|永遠)\S*(?:回答|回覆|回复|答我)\S"#),
        pref(nil, #"我(?:最)?(?:喜欢|喜歡|钟意|鍾意|中意|爱|愛|讨厌|討厭|不喜欢|不喜歡|唔鍾意|唔钟意)(?!你|这|這|那|呢|嗰)\S"#),
    ]

    // MARK: - Relations a person has one of

    /// Folded relation word to the slot it fills. A word that is not here
    /// (daughter, friend, dog) gets no slot.
    private static let singleRelations: [String: String] = {
        let groups: [String: [String]] = [
            "spouse": ["wife", "husband", "spouse", "frau", "ehefrau", "mann", "ehemann", "femme", "épouse", "mari", "époux",
                       "esposa", "mujer", "esposo", "marido", "moglie", "marito", "mulher", "жену", "мужа", "дружину", "жінку",
                       "чоловіка", "γυναίκα", "σύζυγος", "άντρας", "άνδρας", "妻", "夫", "아내", "남편", "老婆", "妻子", "太太",
                       "老公", "丈夫", "先生"],
            "partner": ["partner", "girlfriend", "boyfriend", "fiancé", "fiancée", "fiance", "fiancee", "partnerin",
                        "lebensgefährte", "lebensgefährtin", "verlobte", "verlobter", "verlobten", "partenaire", "copine",
                        "copain", "compagne", "compagnon", "pareja", "novia", "novio", "compagno", "compagna", "fidanzato",
                        "fidanzata", "parceiro", "parceira", "namorado", "namorada", "noivo", "noiva", "девушку", "парня",
                        "дівчину", "хлопця", "σύντροφος", "κοπέλα", "彼女", "彼氏", "여자친구", "남자친구", "女朋友", "男朋友", "女友", "男友"],
            "mother": ["mother", "mom", "mum", "mam", "mutter", "mama", "mami", "mère", "maman", "madre", "mamá", "mamma",
                       "mãe", "mamãe", "маму", "мать", "матір", "μητέρα", "μαμά", "母", "엄마", "어머니", "妈妈", "媽媽", "母親", "母亲"],
            "father": ["father", "dad", "vater", "papa", "papi", "père", "padre", "papá", "papà", "pai", "papai", "папу",
                       "отца", "тата", "батька", "πατέρας", "μπαμπάς", "父", "아빠", "아버지", "爸爸", "父親", "父亲"],
            "boss": ["boss", "manager", "chef", "chefin", "patron", "patronne", "cheffe", "jefe", "jefa", "capo", "chefe",
                     "начальника", "начальницу", "начальницю", "αφεντικό", "上司", "상사", "老板", "老闆", "主管"],
        ]
        var result: [String: String] = [:]
        for (slot, words) in groups {
            for word in words { result[MemoryText.fold(word)] = slot }
        }
        return result
    }()
}
