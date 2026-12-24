//
//  MemoryStore.swift
//  AIGoodbye
//
//  Private memory: facts the user chooses to save so the AI remembers them
//  across conversations ("I'm vegetarian", "I write Swift", "my daughter is
//  called Mia").
//
//  Everything here is opt-in, visible, editable and deletable by the user,
//  and never leaves the device - the whole point of doing this locally is
//  that a cloud assistant cannot make the same promise.
//
//  Since 4.0 a fact also has a category, a source, an optional project (a
//  folder; nil means it applies everywhere), a pin and three dates. The file
//  is still `facts.json` and still a plain list, so the facts of earlier
//  versions load as they are: the new fields are filled in on reading.
//

import Foundation
import Combine

nonisolated struct MemoryFact: Identifiable, Codable, Equatable, Sendable {

    enum Category: String, Codable, CaseIterable, Sendable {
        case aboutMe, preferences, people, work, other

        /// Section title on the Memory screen.
        var title: String {
            switch self {
            case .aboutMe: return L10n.text("About me")
            case .preferences: return L10n.text("Preferences")
            case .people: return L10n.text("People")
            case .work: return L10n.text("Work")
            case .other: return L10n.text("Other")
            }
        }
    }

    /// How the fact got here.
    enum Source: String, Codable, CaseIterable, Sendable {
        /// Typed on the Memory screen.
        case typed
        /// "Remember that ..." in a chat.
        case chat
        /// Offered by the app from something the user wrote, and accepted.
        case suggested

        var title: String {
            switch self {
            case .typed: return L10n.text("Typed in")
            case .chat: return L10n.text("Saved from a chat")
            case .suggested: return L10n.text("Suggested by the app")
            }
        }
    }

    var id: UUID
    var text: String
    var category: Category
    var source: Source
    /// The folder ("project") this fact belongs to; nil for a fact that
    /// applies in every chat.
    var projectId: UUID?
    /// Pinned facts go into every prompt; the others only when they fit the
    /// question (`MemorySelector`).
    var isPinned: Bool
    var createdAt: Date
    var updatedAt: Date
    /// When a prompt last carried this fact; nil until one has.
    var lastUsedAt: Date?

    /// - Parameter category: nil files the fact by what it says
    ///   (`MemoryRules.category`).
    init(
        id: UUID = UUID(),
        text: String,
        category: Category? = nil,
        source: Source = .typed,
        projectId: UUID? = nil,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.category = category ?? MemoryRules.category(of: text)
        self.source = source
        self.projectId = projectId
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.lastUsedAt = lastUsedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, category, source, projectId, isPinned, createdAt, updatedAt, lastUsedAt
    }

    /// Reads a fact of any version. Before 4.0 a fact was an id, a text and
    /// a date; whatever is missing gets the value it would have had. A
    /// category or source this version does not know (a file written by a
    /// later one) reads as "other" and "typed" rather than failing: one
    /// unreadable fact would make the whole file unreadable, and an
    /// unreadable file is never written to again (`loadFailed`).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        let created = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        createdAt = created
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? created
        lastUsedAt = try container.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        projectId = try container.decodeIfPresent(UUID.self, forKey: .projectId)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        if let raw = try container.decodeIfPresent(String.self, forKey: .category) {
            category = Category(rawValue: raw) ?? .other
        } else {
            category = MemoryRules.category(of: text)
        }
        source = (try container.decodeIfPresent(String.self, forKey: .source)).flatMap(Source.init(rawValue:)) ?? .typed
    }
}

/// What saving a fact did, so the chat can say so (`MemoryAnswers`).
nonisolated enum MemorySaveOutcome: Equatable, Sendable {
    /// A new fact.
    case added(MemoryFact)
    /// About the same single thing as an earlier fact (a name, a home
    /// town): the earlier one now reads as the new one.
    case replaced(previous: MemoryFact, fact: MemoryFact)
    /// Already there, in the same words.
    case alreadyKnown(MemoryFact)
    /// Nothing to save: the text was empty.
    case rejected

    /// The fact as it is stored now.
    var fact: MemoryFact? {
        switch self {
        case .added(let fact), .replaced(_, let fact), .alreadyKnown(let fact): return fact
        case .rejected: return nil
        }
    }
}

@MainActor
final class MemoryStore: ObservableObject {
    static let shared = MemoryStore()

    /// Every fact, global and of every project, oldest first. Use
    /// `facts(inProject:)` and `factsVisible(inProject:)` for one scope.
    @Published private(set) var facts: [MemoryFact] = []
    /// Master switch. Off means nothing is stored or sent to the model.
    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey) }
    }

    private static let enabledKey = "memory_enabled"

    /// How many facts are kept: for every chat, and for each project. It
    /// was 50 in all while the whole list went into every prompt; now that
    /// only the facts that fit the question do, the list can be long.
    nonisolated static let maxGlobalFacts = 400
    nonisolated static let maxProjectFacts = 150
    /// A fact is a sentence, not a document.
    nonisolated static let maxCharacters = 300

    private let fileURL: URL
    private let defaults: UserDefaults

    private static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AiGoodbyeMemory", isDirectory: true)
    }

    /// - Parameters:
    ///   - directory: where `facts.json` lives. Nil is the app's own
    ///     folder; tests pass a temporary one.
    ///   - defaults: where the on/off switch is kept.
    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        let dir = directory ?? Self.defaultDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = false // memory is worth restoring
            var mutable = dir
            try? mutable.setResourceValues(values)
        }
        fileURL = dir.appendingPathComponent("facts.json")
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        load()
    }

    // MARK: - Reading

    /// The facts of one scope: a project's own, or with nil the global ones.
    func facts(inProject projectId: UUID?) -> [MemoryFact] {
        facts.filter { $0.projectId == projectId }
    }

    /// What a chat may use: the global facts, and the project's when the
    /// chat is in one. Empty while memory is switched off.
    func factsVisible(inProject projectId: UUID?) -> [MemoryFact] {
        guard isEnabled else { return [] }
        return facts.filter { $0.projectId == nil || $0.projectId == projectId }
    }

    // MARK: - Saving

    /// Kept as it was for the Memory screen and the demo content: a typed,
    /// global fact. New code calls `remember`, which says what happened.
    func add(_ text: String) {
        remember(text)
    }

    /// Save a fact.
    ///
    /// - A fact already there in the same words (case, accents and closing
    ///   punctuation aside) is not saved twice.
    /// - A fact about a single thing the user has one of (name, home town,
    ///   job, birthday, preferred language and the like, see `MemoryRules`)
    ///   replaces the earlier fact about it: after "I live in Lindau", "I
    ///   live in Bregenz now" leaves one home town, not two for the model
    ///   to choose between. The earlier fact keeps its id, its pin and the
    ///   date it was first saved.
    /// - Scopes are separate: a project's fact never replaces a global one.
    ///
    /// - Parameter category: nil files it by what it says.
    @discardableResult
    func remember(
        _ text: String,
        category: MemoryFact.Category? = nil,
        source: MemoryFact.Source = .typed,
        projectId: UUID? = nil,
        pinned: Bool = false,
        now: Date = Date()
    ) -> MemorySaveOutcome {
        let cleaned = Self.cleaned(text)
        guard !cleaned.isEmpty else { return .rejected }

        let key = MemoryText.normalized(cleaned)
        if let index = facts.firstIndex(where: { $0.projectId == projectId && MemoryText.normalized($0.text) == key }) {
            if pinned, !facts[index].isPinned {
                facts[index].isPinned = true
                save()
            }
            return .alreadyKnown(facts[index])
        }

        let rule = MemoryRules.match(cleaned)
        if let slot = rule?.slotKey,
           let index = facts.lastIndex(where: { $0.projectId == projectId && self.slotKey(of: $0) == slot }) {
            let previous = facts[index]
            facts[index].text = cleaned
            facts[index].category = category ?? rule?.category ?? previous.category
            facts[index].source = source
            facts[index].updatedAt = now
            if pinned { facts[index].isPinned = true }
            let fact = facts[index]
            // Lists from before 4.0 can hold several facts about the same
            // thing; the newest statement settles all of them.
            facts.removeAll { $0.id != fact.id && $0.projectId == projectId && self.slotKey(of: $0) == slot }
            save()
            return .replaced(previous: previous, fact: fact)
        }

        let fact = MemoryFact(
            text: cleaned, category: category ?? rule?.category ?? .other, source: source,
            projectId: projectId, isPinned: pinned, createdAt: now
        )
        facts.append(fact)
        trim(scope: projectId)
        save()
        return .added(fact)
    }

    func update(_ fact: MemoryFact, text: String) {
        guard let index = facts.firstIndex(where: { $0.id == fact.id }) else { return }
        let cleaned = Self.cleaned(text)
        // An edit that empties a fact is not saved: an empty line in the
        // prompt tells the model nothing. Deleting is a separate action.
        guard !cleaned.isEmpty else { return }
        facts[index].text = cleaned
        facts[index].updatedAt = Date()
        save()
    }

    func setPinned(_ pinned: Bool, for fact: MemoryFact) {
        guard let index = facts.firstIndex(where: { $0.id == fact.id }), facts[index].isPinned != pinned else { return }
        facts[index].isPinned = pinned
        save()
    }

    func setCategory(_ category: MemoryFact.Category, for fact: MemoryFact) {
        guard let index = facts.firstIndex(where: { $0.id == fact.id }), facts[index].category != category else { return }
        facts[index].category = category
        save()
    }

    /// Move a fact to a project, or with nil make it global.
    func move(_ fact: MemoryFact, toProject projectId: UUID?) {
        guard let index = facts.firstIndex(where: { $0.id == fact.id }), facts[index].projectId != projectId else { return }
        facts[index].projectId = projectId
        trim(scope: projectId)
        save()
    }

    /// Note that a prompt carried these facts (`PromptBuilder.Output.usedFactIds`).
    func markUsed(_ ids: [UUID], at date: Date = Date()) {
        let used = Set(ids)
        guard !used.isEmpty else { return }
        var changed = false
        for index in facts.indices where used.contains(facts[index].id) {
            facts[index].lastUsedAt = date
            changed = true
        }
        if changed { save() }
    }

    // MARK: - Deleting

    func delete(_ fact: MemoryFact) {
        facts.removeAll { $0.id == fact.id }
        save()
    }

    /// Everything: the global facts and every project's.
    func deleteAll() {
        facts.removeAll()
        save()
    }

    /// One scope: a project's facts (when its folder is deleted), or with
    /// nil the global ones. Returns what was deleted.
    @discardableResult
    func deleteAll(inProject projectId: UUID?) -> [MemoryFact] {
        let doomed = facts.filter { $0.projectId == projectId }
        guard !doomed.isEmpty else { return [] }
        facts.removeAll { $0.projectId == projectId }
        save()
        return doomed
    }

    /// Facts of projects whose folder no longer exists.
    func deleteFacts(ofProjectsNotIn existing: Set<UUID>) {
        let before = facts.count
        facts.removeAll { fact in fact.projectId.map { !existing.contains($0) } ?? false }
        if facts.count != before { save() }
    }

    /// "Forget that I live in Lindau": delete the facts that say what
    /// `query` says, among the global ones and the project's. Returns them,
    /// so the chat can name what it forgot and `restore` can undo it.
    @discardableResult
    func forget(matching query: String, inProject projectId: UUID? = nil) -> [MemoryFact] {
        let doomed = matches(for: query, inProject: projectId)
        guard !doomed.isEmpty else { return [] }
        let ids = Set(doomed.map(\.id))
        facts.removeAll { ids.contains($0.id) }
        save()
        return doomed
    }

    /// The facts `forget(matching:)` would delete.
    func matches(for query: String, inProject projectId: UUID? = nil) -> [MemoryFact] {
        Self.factsMatching(query, in: facts.filter { $0.projectId == nil || $0.projectId == projectId })
    }

    /// Put deleted facts back (undo of `forget` or `delete`).
    func restore(_ deleted: [MemoryFact]) {
        let present = Set(facts.map(\.id))
        let missing = deleted.filter { !present.contains($0.id) }
        guard !missing.isEmpty else { return }
        facts.append(contentsOf: missing)
        facts.sort { $0.createdAt < $1.createdAt }
        save()
    }

    /// Which of `facts` say what `query` says. Pure, so it can be tested.
    ///
    /// A fact matches when it is the query, contains it, or contains every
    /// content word of it ("ich in Lindau wohne" finds "Ich wohne in
    /// Lindau"; of a longer query, three words in four). A bare "my name",
    /// "meinen Wohnort" finds the fact that fills that slot, whatever its
    /// words. Deliberately no looser than that: this deletes.
    nonisolated static func factsMatching(_ query: String, in facts: [MemoryFact]) -> [MemoryFact] {
        let wanted = MemoryText.normalized(query)
        guard wanted.count >= 2 else { return [] }
        let queryTerms = Array(Set(MemoryText.terms(of: query)))
        let slots = queryTerms.count <= 2 ? MemoryConcepts.slots(in: queryTerms) : []

        return facts.filter { fact in
            let text = MemoryText.normalized(fact.text)
            if text == wanted { return true }
            if wanted.count >= 4, text.contains(wanted) { return true }
            if !slots.isEmpty, let slot = MemoryRules.slotKey(of: fact.text), slots.contains(slot) { return true }
            guard !queryTerms.isEmpty else { return false }
            let factTerms = Set(MemoryText.terms(of: fact.text))
            let found = queryTerms.filter { term in
                factTerms.contains(term) || factTerms.contains { MemoryText.related(term, $0) }
            }.count
            let needed = queryTerms.count <= 3 ? queryTerms.count : Int((Double(queryTerms.count) * 0.75).rounded(.up))
            return found >= needed
        }
    }

    // MARK: - For the prompt

    /// The facts for one message: the pinned ones, and of the rest those
    /// that fit the question. See `MemorySelector.select`. Empty while
    /// memory is off. Call `markUsed` with the result's `usedIds` once the
    /// message has gone to the model.
    func select(
        for question: String,
        inProject projectId: UUID? = nil,
        limits: MemorySelector.Limits,
        embedder: MemoryEmbedder = .none
    ) -> MemorySelector.Selection {
        MemorySelector.select(for: question, from: factsVisible(inProject: projectId), projectId: projectId,
                              limits: limits, embedder: embedder)
    }

    /// Block of remembered facts for the system prompt, or empty: the newest
    /// global facts that fit in `maxTokens`, listed oldest first.
    ///
    /// Capped because the whole store - 50 facts of up to 300 characters, a
    /// few thousand tokens - went into every prompt. On Apple Intelligence's
    /// 4K window that failed every turn with "too long", advice ("start a new
    /// chat") that could not help; on a downloaded model it crowded out the
    /// conversation itself.
    ///
    /// This is what `MLXService.systemPrompt(for:memoryTokens:model:)`
    /// uses. `PromptBuilder` replaces both: pinned facts in the system
    /// prompt, the ones that fit the question next to the question.
    func promptBlock(maxTokens: Int) -> String {
        let global = facts.filter { $0.projectId == nil }
        guard isEnabled, !global.isEmpty else { return "" }
        return Self.promptBlock(for: global.map(\.text), maxTokens: maxTokens)
    }

    nonisolated static let promptHeader = "Things the user has asked you to remember about them:"

    /// Pure, so the budget is testable. Costs use the same script-aware
    /// estimate as the history budget (`MLXService.weightedLength`, ~3
    /// characters per token).
    nonisolated static func promptBlock(for facts: [String], maxTokens: Int) -> String {
        var budget = maxTokens - MLXService.weightedLength(of: promptHeader) / 3
        var kept: [String] = []
        for fact in facts.reversed() {
            let line = "- \(fact)"
            let cost = max(1, MLXService.weightedLength(of: line) / 3)
            guard cost <= budget else { break }
            budget -= cost
            kept.append(line)
        }
        guard !kept.isEmpty else { return "" }
        return promptHeader + "\n" + kept.reversed().joined(separator: "\n")
    }

    // MARK: - Detecting "remember this"

    /// Recognizes an explicit request to remember something and returns the
    /// fact to store. Deliberately conservative: memory is only ever written
    /// when the user clearly asks for it.
    ///
    /// `MemoryExtractor.command(in:)` builds on this and also knows
    /// "forget ..." and "what do you remember about me?".
    nonisolated static func requestedFact(in message: String) -> String? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = text.lowercased()
        for trigger in prefixTriggers where lowered.hasPrefix(trigger) {
            var fact = String(text.dropFirst(trigger.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            // "Note that I like tea" keeps its subject.
            if trigger == "note that i " { fact = "I " + fact }
            return fact.isEmpty ? nil : fact
        }
        for trigger in suffixTriggers where lowered.hasSuffix(trigger) {
            let fact = String(text.dropLast(trigger.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "、,，。"))
            return fact.isEmpty ? nil : fact
        }
        return nil
    }

    /// The phrases the Memory screen tells people to use, in every app
    /// language (the tip is translated, so the triggers must be too;
    /// English-only triggers made the feature dead in 12 of 13 languages).
    /// Lower-case; the English ones stay available in every language.
    nonisolated static let prefixTriggers: [String] = [
        // English
        "remember that ", "remember this: ", "remember: ",
        "keep in mind that ", "note that i ", "don't forget that ",
        // German
        "merk dir, dass ", "merke dir, dass ", "merk dir dass ", "merke dir dass ",
        // Spanish
        "recuerda que ", "acuérdate de que ",
        // French
        "retiens que ", "souviens-toi que ", "rappelle-toi que ",
        // Italian
        "ricorda che ", "ricordati che ",
        // Portuguese
        "lembre-se de que ", "lembre-se que ", "lembre que ",
        // Russian
        "запомни, что ", "запомни что ",
        // Ukrainian
        "запам'ятай, що ", "запам'ятай що ", "запам’ятай, що ", "запам’ятай що ",
        // Greek
        "θυμήσου ότι ", "να θυμάσαι ότι ",
        // Korean
        "기억해 줘: ", "기억해: ", "기억해줘: ",
        // Chinese (Simplified and Traditional)
        "记住：", "记住:", "记住，", "记住,", "請記住：", "請記住:", "記住：", "記住:", "記住，", "記住,",
        // ...and bare, the way people write it ("记住我对花生过敏") and the
        // way the Memory tip shows it. After the punctuated forms, which
        // must win so the punctuation is not left on the fact.
        "记住", "記住", "請記住", "请记住"
    ]

    /// Verb-final languages put the request at the end.
    nonisolated static let suffixTriggers: [String] = [
        // Japanese
        "を覚えておいてください", "を覚えておいて", "を覚えておいてね", "を覚えて",
        // Korean
        "를 기억해 줘", "을 기억해 줘", "를 기억해줘", "을 기억해줘", "를 기억해", "을 기억해",
        // Without an object particle ("...라는 걸 기억해 줘", "...다고
        // 기억해줘"). Space-led, so the particle stays with the fact; after
        // the forms above so those still strip their particle.
        " 기억해 줘", " 기억해줘", " 기억해"
    ]

    // MARK: - Housekeeping

    /// One line, at most `maxCharacters`.
    nonisolated static func cleaned(_ text: String) -> String {
        String(MemoryText.oneLine(text).prefix(maxCharacters)).trimmingCharacters(in: .whitespaces)
    }

    /// Slot of each fact, remembered by id and text: working it out runs a
    /// few hundred patterns, and `remember` asks for every fact of a scope.
    private var slotCache: [UUID: (text: String, slot: String?)] = [:]

    private func slotKey(of fact: MemoryFact) -> String? {
        if let cached = slotCache[fact.id], cached.text == fact.text { return cached.slot }
        let slot = MemoryRules.slotKey(of: fact.text)
        slotCache[fact.id] = (fact.text, slot)
        return slot
    }

    /// Keep a scope within its limit. What goes is the fact that has been
    /// left alone longest - not pinned, and neither changed nor used for
    /// the longest time - rather than simply the oldest: a name saved on
    /// the first day and used every day since should outlive last month's
    /// one-off.
    private func trim(scope projectId: UUID?) {
        let limit = projectId == nil ? Self.maxGlobalFacts : Self.maxProjectFacts
        var inScope = facts.filter { $0.projectId == projectId }
        while inScope.count > limit {
            let candidates = inScope.contains { !$0.isPinned } ? inScope.filter { !$0.isPinned } : inScope
            guard let doomed = candidates.min(by: { Self.lastTouched($0) < Self.lastTouched($1) }) else { return }
            facts.removeAll { $0.id == doomed.id }
            inScope.removeAll { $0.id == doomed.id }
            slotCache[doomed.id] = nil
        }
    }

    nonisolated static func lastTouched(_ fact: MemoryFact) -> Date {
        max(fact.updatedAt, fact.lastUsedAt ?? .distantPast)
    }

    // MARK: - Persistence

    /// True when the file exists but could not be read. Saving then is
    /// refused: writing the empty in-memory list over it would erase every
    /// fact the user ever saved.
    private(set) var loadFailed = false

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([MemoryFact].self, from: data) else {
            loadFailed = true
            return
        }
        facts = decoded
    }

    private func save() {
        guard !loadFailed, let data = try? JSONEncoder().encode(facts) else { return }
        try? data.write(to: fileURL, options: .atomic)
        // Readable at launch after the first unlock: `.complete` kept the
        // file unreadable while the device was locked, which is exactly
        // when a background launch read it, decided the list was empty,
        // and could have overwritten it.
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path
        )
    }
}
