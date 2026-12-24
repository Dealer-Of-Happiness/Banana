//
//  OnlineLookup.swift
//  AIGoodbye
//
//  Looking a term up on Wikipedia, for the user who asks the app to.
//
//  The app is offline and stays offline: this is one switch, off until
//  the user turns it on, and with it off no function here opens a
//  connection. With it on, a question about a person, a place, a thing or
//  a term can be answered from the opening of its Wikipedia article
//  instead of from a small model's memory, which is where the invented
//  biographies come from (see `TurnContext`, `PeopleGuard`).
//
//  What leaves the device is the search words, a few words taken out of
//  the question, never the question itself, the chat or a file. It goes
//  straight to wikipedia.org (Wikimedia's public search and summary
//  interfaces), with no cookies, no cache, no account, and a name that
//  says who is asking. One search and at most two articles per language,
//  never repeated on failure. Every request is written to `NetworkAudit`
//  with the words it carried, so the Privacy Center shows what went out.
//

import Foundation

nonisolated enum OnlineLookup {

    // MARK: - The switch

    /// The one setting. Absent means off.
    static let enabledKey = "online_lookup_enabled"

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    enum Failure: Error, Equatable {
        /// The switch is off. Nothing was sent.
        case off
        /// The question names nothing to look up. Nothing was sent.
        case nothingToLookUp
        /// Wikipedia has no article for the words.
        case notFound
        /// No connection, a timeout, or an answer that is not what the
        /// interface promises.
        case unreachable
        /// A link the app does not open: not http(s), or to this device
        /// or the local network. Nothing was sent.
        case refused
        /// More than the app reads in one go.
        case tooLarge
        /// A link to something that is not a web page (a PDF, a picture).
        case notAPage
    }

    // MARK: - How requests leave the device

    /// The session and the name lookup every request goes through. Tests
    /// put their own in; the app uses `live`.
    struct Transport: Sendable {
        let session: URLSession
        /// The addresses a host name stands for, to refuse a name that
        /// leads into the local network (`LinkReader`).
        let resolve: @Sendable (String) async -> [String]
        /// The lookup is made from a private chat: the network log lists
        /// the request and its host, not what was looked up
        /// (`NetworkAudit.describe`).
        var withholdsWords = false

        init(session: URLSession, resolve: @escaping @Sendable (String) async -> [String]) {
            self.session = session
            self.resolve = resolve
        }

        static let live = Transport(session: URLSession(configuration: configuration()),
                                    resolve: { host in await LinkReader.addresses(of: host) })

        /// Nothing kept between requests and nothing sent along: no
        /// cookies, no cache, no stored passwords. Short timeouts, because
        /// the user is waiting for an answer the model can also give.
        static func configuration() -> URLSessionConfiguration {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCredentialStorage = nil
            configuration.timeoutIntervalForRequest = 8
            configuration.timeoutIntervalForResource = 15
            configuration.waitsForConnectivity = false
            configuration.httpMaximumConnectionsPerHost = 2
            NetworkAudit.observe(configuration)
            return configuration
        }
    }

    /// Who is asking, as Wikimedia's rules for automatic clients want it.
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "4"
        return "AiGoodbye/\(version) (https://aigoodbye.ai; offline assistant, lookup switched on by its user)"
    }

    /// One request, once: no cookies, a size limit enforced while the
    /// answer arrives, and every redirect put to `redirect` first.
    ///
    /// - Parameter purpose: what the log says about it (`NetworkAudit`).
    /// - Parameter redirect: the request to follow instead, or nil to stop.
    static func fetch(_ url: URL, accept: String, language: String? = nil, limit: Int, purpose: String, transport: Transport,
                      redirect: @escaping @Sendable (URLRequest) async -> URLRequest?) async throws -> (data: Data, response: HTTPURLResponse) {
        // Off the caller's thread: the chat calls this from the main
        // actor, and an answer of two megabytes is counted byte by byte.
        let loading = Task.detached(priority: .userInitiated) {
            try await load(url, accept: accept, language: language, limit: limit, purpose: purpose, transport: transport,
                           redirect: redirect)
        }
        return try await withTaskCancellationHandler {
            try await loading.value
        } onCancel: {
            loading.cancel()
        }
    }

    private static func load(_ url: URL, accept: String, language: String?, limit: Int, purpose: String, transport: Transport,
                             redirect: @escaping @Sendable (URLRequest) async -> URLRequest?) async throws -> (data: Data, response: HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let language { request.setValue(language, forHTTPHeaderField: "Accept-Language") }
        let logged = transport.withholdsWords ? NetworkAudit.privateLookupPurpose : purpose
        NetworkAudit.describe(&request, as: logged, withholdingPath: transport.withholdsWords)
        let follower = Follower(purpose: logged, withholdsPath: transport.withholdsWords, redirect: redirect)
        do {
            let (bytes, response) = try await transport.session.bytes(for: request, delegate: follower)
            guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
            // A redirect the app did not follow arrives as the answer.
            if follower.stopped || (300...399).contains(http.statusCode) {
                bytes.task.cancel()
                throw Failure.refused
            }
            if http.expectedContentLength > Int64(limit) {
                bytes.task.cancel()
                throw Failure.tooLarge
            }
            var data = Data()
            data.reserveCapacity(min(limit, max(0, Int(clamping: http.expectedContentLength))))
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit {
                    bytes.task.cancel()
                    throw Failure.tooLarge
                }
            }
            // For the size column of the Privacy Center's list.
            // (The log has a withheld address as the host alone.)
            var listed = url
            if transport.withholdsWords, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.path = ""
                parts.query = nil
                listed = parts.url ?? url
            }
            NetworkAudit.noteReceived(Int64(data.count), from: listed)
            return (data, http)
        } catch let failure as Failure {
            throw failure
        } catch {
            // A redirect the app refused ends the request, which arrives
            // here as a cancellation.
            if follower.stopped { throw Failure.refused }
            // The chat was closed or the answer stopped: not a failure of
            // the site.
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            throw Failure.unreachable
        }
    }

    /// Decides every redirect, and keeps count: five and no more.
    nonisolated private final class Follower: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let purpose: String
        private let withholdsPath: Bool
        private let redirect: @Sendable (URLRequest) async -> URLRequest?
        private let lock = NSLock()
        private var hops = 0
        private var refused = false

        init(purpose: String, withholdsPath: Bool = false, redirect: @escaping @Sendable (URLRequest) async -> URLRequest?) {
            self.purpose = purpose
            self.withholdsPath = withholdsPath
            self.redirect = redirect
        }

        var stopped: Bool {
            lock.lock()
            defer { lock.unlock() }
            return refused
        }

        private func count() -> Int {
            lock.lock()
            defer { lock.unlock() }
            hops += 1
            return hops
        }

        private func refuse() {
            lock.lock()
            refused = true
            lock.unlock()
        }

        /// The form with a completion handler: written as an `async`
        /// method, this delegate call crashed the compiler of Xcode 27.1
        /// in the app's build.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let purpose = purpose, redirect = redirect, withholdsPath = withholdsPath
            let hop = count()
            Task {
                guard hop <= 5, var next = await redirect(request) else {
                    self.refuse()
                    // Not only "do not follow": nothing more of this answer
                    // is wanted either.
                    task.cancel()
                    completionHandler(nil)
                    return
                }
                // Cookies a redirect tries to set are not carried on.
                next.httpShouldHandleCookies = false
                next.setValue(nil, forHTTPHeaderField: "Cookie")
                NetworkAudit.describe(&next, as: purpose, withholdingPath: withholdsPath)
                completionHandler(next)
            }
        }
    }

    // MARK: - Wikipedia

    struct Article: Equatable, Sendable {
        let title: String
        /// The opening of the article, as plain text.
        let extract: String
        let url: URL
        /// The edition it comes from: "de", "en", "zh".
        let edition: String

        /// The reference for the chat to show under the answer.
        func source(language: AppLanguage) -> Source {
            Source(title: title, url: url, quote: Source.shortened(extract), origin: .wikipedia,
                   licence: Phrases.for(language).wikipediaLicence)
        }
    }

    /// Where an answer's facts come from, for a citation.
    struct Source: Equatable, Sendable {
        enum Origin: String, Sendable {
            case wikipedia
            case webPage
        }

        let title: String
        let url: URL
        /// The words the answer rests on, cut to a few lines.
        let quote: String
        let origin: Origin
        /// Under which terms the text may be quoted; nil for a web page,
        /// whose terms the app does not know.
        let licence: String?

        static func shortened(_ text: String, limit: Int = 280) -> String {
            let line = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard line.count > limit else { return line }
            let cut = line.prefix(limit)
            // At the last full word, not in the middle of one.
            let end = cut.lastIndex(of: " ") ?? cut.endIndex
            return cut[..<end].trimmingCharacters(in: .whitespaces) + " …"
        }

        /// One line for under an answer: "Quelle: Wikipedia, „Lindau
        /// (Bodensee)“ (https://de.wikipedia.org/...). Text: CC BY-SA 4.0."
        func line(language: AppLanguage) -> String {
            let phrases = Phrases.for(language)
            let named = (origin == .wikipedia ? phrases.sourceWikipedia : phrases.sourcePage)
                .replacingOccurrences(of: "{title}", with: title)
                .replacingOccurrences(of: "{url}", with: url.absoluteString)
            return licence.map { named + " " + $0 } ?? named
        }
    }

    static let licenceURL = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")

    /// The Wikipedia article that best fits what `question` asks about, in
    /// the question's language, or in English when that edition has none.
    ///
    /// - Throws: `Failure`. `.off` and `.nothingToLookUp` mean nothing was
    ///   sent.
    static func article(for question: String, language: AppLanguage, defaults: UserDefaults = .standard,
                        transport: Transport = .live) async throws -> Article {
        guard isEnabled(in: defaults) else { throw Failure.off }
        guard let words = searchWords(for: question) else { throw Failure.nothingToLookUp }
        let asked = Tools.resolved(language, for: question)
        var editions = [edition(for: asked)]
        if editions[0].host != "en.wikipedia.org" { editions.append(edition(for: .english)) }
        for edition in editions {
            if let article = try await article(matching: words, in: edition, transport: transport) { return article }
        }
        throw Failure.notFound
    }

    struct Edition: Equatable {
        let code: String
        let host: String
        /// Chinese is one edition in two scripts; the header picks one.
        let variant: String?
    }

    static func edition(for language: AppLanguage) -> Edition {
        switch language {
        case .mandarin: return Edition(code: "zh", host: "zh.wikipedia.org", variant: "zh-cn")
        case .cantonese: return Edition(code: "zh", host: "zh.wikipedia.org", variant: "zh-hk")
        case .traditionalChinese: return Edition(code: "zh", host: "zh.wikipedia.org", variant: "zh-tw")
        case .portuguese: return Edition(code: "pt", host: "pt.wikipedia.org", variant: nil)
        case .automatic: return Edition(code: "en", host: "en.wikipedia.org", variant: nil)
        default: return Edition(code: language.rawValue, host: language.rawValue + ".wikipedia.org", variant: nil)
        }
    }

    /// Only on to another page of Wikipedia, and only encrypted.
    private static func withinWikipedia(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, url.scheme == "https", let host = url.host()?.lowercased(),
              host.hasSuffix(".wikipedia.org") else { return nil }
        return request
    }

    private static func article(matching words: String, in edition: Edition, transport: Transport) async throws -> Article? {
        var search = URLComponents()
        search.scheme = "https"
        search.host = edition.host
        search.path = "/w/rest.php/v1/search/page"
        search.queryItems = [URLQueryItem(name: "q", value: words), URLQueryItem(name: "limit", value: "3")]
        guard let searchURL = search.url else { return nil }
        let found = try await fetch(searchURL, accept: "application/json", language: edition.variant, limit: 200_000,
                                    purpose: L10n.text("Wikipedia search: \(words)"), transport: transport,
                                    redirect: { request in withinWikipedia(request) })
        guard found.response.statusCode == 200 else { throw Failure.unreachable }
        // Two candidates at most: the first hit, and the next one when the
        // first is a list of meanings ("Lindau" the town, the island, ...).
        for key in pageKeys(inSearchResult: found.data).prefix(2) {
            guard let encoded = key.addingPercentEncoding(withAllowedCharacters: pathSegment),
                  let summaryURL = URL(string: "https://\(edition.host)/api/rest_v1/page/summary/\(encoded)") else { continue }
            let summary = try await fetch(summaryURL, accept: "application/json", language: edition.variant, limit: 200_000,
                                          purpose: L10n.text("Wikipedia article: \(key)"), transport: transport,
                                          redirect: { request in withinWikipedia(request) })
            if summary.response.statusCode == 404 { continue }
            guard summary.response.statusCode == 200 else { throw Failure.unreachable }
            if let article = article(fromSummary: summary.data, edition: edition) { return article }
        }
        return nil
    }

    /// Everything a title may hold except what would end the path.
    private static let pathSegment: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return allowed
    }()

    /// The page keys of a search answer, best first.
    static func pageKeys(inSearchResult data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pages = object["pages"] as? [[String: Any]] else { return [] }
        return pages.compactMap { $0["key"] as? String }.filter { !$0.isEmpty }
    }

    /// The article of a summary answer; nil for a list of meanings, a
    /// page without text, or anything that is not a summary.
    static func article(fromSummary data: Data, edition: Edition) -> Article? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["type"] as? String ?? "standard") == "standard",
              let title = object["title"] as? String, !title.isEmpty,
              let extract = (object["extract"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !extract.isEmpty
        else { return nil }
        let pages = (object["content_urls"] as? [String: Any])?["desktop"] as? [String: Any]
        let fallback = title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: pathSegment) ?? ""
        guard let url = (pages?["page"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://\(edition.host)/wiki/\(fallback)"),
              url.scheme == "https", url.host()?.hasSuffix(".wikipedia.org") == true else { return nil }
        // The opening is a paragraph or two; a longer one is cut so that
        // it fits beside the question in a small model's context.
        return Article(title: title, extract: String(extract.prefix(4000)), url: url, edition: edition.code)
    }

    // MARK: - What to search for

    /// The words to search for: what the question asks about, without the
    /// question around it. "Wer ist Jonas von Halden?" gives "Jonas von
    /// Halden", "Erzähl mir etwas über den Eiffelturm" gives "Eiffelturm".
    /// Nil when the message names nothing: a sum, a question about the
    /// user or the app, a long message.
    static func searchWords(for question: String) -> String? {
        var text = DocumentAnswers.withoutAttachmentLabel(question)
            .replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Not what the app answers itself: who the user is, what day it
        // is, a sum ("Was ist 17 mal 23?" names nothing to look up).
        guard !text.isEmpty, text.count <= 200, !TurnContext.asksWhoTheUserIs(text),
              !DocumentAnswers.asksForToday(text), Tools.result(for: text, language: .english) == nil else { return nil }
        var asked = false
        for pattern in askingPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges >= 2, let subject = Range(match.range(at: 1), in: text) else { continue }
            text = String(text[subject])
            asked = true
            break
        }
        if !asked {
            // No question the app knows: a name by its capitals ("Kennst
            // du Mara Lindqvist?"), or a message that is only a term.
            if let name = TurnContext.nameCandidate(in: text) {
                text = name
            } else {
                // "Was ist" with its link taken out asks about nothing.
                let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
                guard words.count <= 4, !words.allSatisfy(Tools.fillerWords.contains) else { return nil }
            }
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ?!.,;:¿¡？！。、«»\"“”„"))
        var words = text.split(separator: " ").map(String.init)
        while let first = words.first, leadingWords.contains(first.lowercased()), words.count > 1 { words.removeFirst() }
        while let last = words.last, trailingWords.contains(last.lowercased()), words.count > 1 { words.removeLast() }
        let result = words.joined(separator: " ")
        // A word that only points ("das", "this") names nothing, and
        // neither does a number.
        guard result.count >= 2, result.count <= 80, words.count <= 8, result.contains(where: \.isLetter),
              !pointingWords.contains(result.lowercased()) else { return nil }
        return result
    }

    /// How the languages ask about a person, a place, a thing or a term.
    /// The group is what they ask about.
    private static let askingPatterns: [String] = [
        // German
        #"^(?:und |sag mir,? |weißt du,? )?(?:wer|was) (?:ist|sind|war|waren|bedeutet|heißt) (?:eigentlich |denn |genau )?(.+)$"#,
        #"^(?:und )?wo (?:ist|liegt|liegen|befindet sich) (.+)$"#,
        #"^(?:bitte )?erzähle? mir (?:bitte )?(?:etwas |was |mehr )?(?:über|von) (.+)$"#,
        #"^was (?:weißt|kannst) du (?:mir )?(?:über|von|zu) (.+?)(?: sagen| erzählen)?$"#,
        #"^(?:gib mir |hast du )?(?:infos?|informationen|details) (?:über|zu|von) (.+)$"#,
        #"^(?:erkläre?|definiere|beschreibe?) (?:mir )?(?:bitte )?(?:kurz )?(.+)$"#,
        #"^(?:definition|bedeutung) von (.+)$"#,
        #"^(?:schlage?|suche?|such mal|schau) (?:bitte )?(?:auf |bei |in der |in )?(?:wikipedia )?(?:nach )?(.+?)(?: nach| auf wikipedia| bei wikipedia)?$"#,
        // English
        #"^(?:and |so |tell me,? )?(?:who|what)(?:'s| is| are| was| were) (.+)$"#,
        #"^what does (.+?) mean$"#,
        #"^where(?:'s| is| are| was) (.+)$"#,
        #"^(?:please )?tell me (?:more |something |a bit )?about (.+)$"#,
        #"^what do you know about (.+)$"#,
        #"^(?:give me |any )?(?:info|information|details) (?:about|on) (.+)$"#,
        #"^(?:please )?(?:explain|define|describe) (.+)$"#,
        #"^(?:definition|meaning) of (.+)$"#,
        #"^(?:please )?(?:look up|search for|search wikipedia for|search) (.+?)(?: on wikipedia)?$"#,
        // French
        #"^(?:qui|qu'est-ce que|qu'est-ce qu'|c'est quoi|c'est qui) (?:est |était |sont )?(.+)$"#,
        #"^où (?:est|se trouve|sont) (.+)$"#,
        #"^parle-moi (?:de |d'|du |des )(.+)$"#,
        #"^que sais-tu (?:de |d'|du |des |sur )(.+)$"#,
        #"^(?:infos?|informations?) sur (.+)$"#,
        #"^(?:explique|explique-moi|définis) (.+)$"#,
        // Spanish
        #"^¿?(?:quién|quien) (?:es|fue|era|son) (.+)$"#,
        #"^¿?(?:qué|que) (?:es|son|significa) (.+)$"#,
        #"^¿?(?:dónde|donde) (?:está|queda|están) (.+)$"#,
        #"^háblame (?:de|sobre) (.+)$"#,
        #"^¿?(?:qué|que) sabes (?:de|sobre) (.+)$"#,
        #"^info(?:rmación)? sobre (.+)$"#,
        #"^(?:explica|explícame|define) (.+)$"#,
        // Italian
        #"^chi (?:è|era|fu|sono) (.+)$"#,
        #"^(?:che )?cos(?:'è|a è|a sono|a significa) (.+)$"#,
        #"^(?:dov'è|dove si trova|dove sono) (.+)$"#,
        #"^parlami (?:di |del |della |dei |delle |dell')(.+)$"#,
        #"^cosa sai (?:di |del |della |su )(.+)$"#,
        #"^info(?:rmazioni)? su (.+)$"#,
        #"^(?:spiega|spiegami|definisci) (.+)$"#,
        // Portuguese
        #"^quem (?:é|foi|era|são) (.+)$"#,
        #"^o que (?:é|são|significa) (.+)$"#,
        #"^onde (?:fica|está|ficam) (.+)$"#,
        #"^(?:me fale|fale-me|fala-me) (?:de|sobre|do|da) (.+)$"#,
        #"^o que você sabe sobre (.+)$"#,
        #"^info(?:rmações|rmação)? sobre (.+)$"#,
        #"^(?:explique|explica|defina) (.+)$"#,
        // Russian
        #"^(?:кто|что) (?:такой|такая|такие|такое|это|был|была|значит|означает) (.+)$"#,
        #"^где (?:находится|находятся|расположен[аоы]?) (.+)$"#,
        #"^расскажи (?:мне )?(?:о|об|про) (.+)$"#,
        #"^что ты знаешь (?:о|об|про) (.+)$"#,
        #"^информаци[яюи] (?:о|об|про) (.+)$"#,
        #"^(?:объясни|определи) (.+)$"#,
        // Ukrainian
        #"^(?:хто|що) (?:такий|така|такі|таке|це|був|була|означає) (.+)$"#,
        #"^де (?:знаходиться|знаходяться|розташован[аоеі]) (.+)$"#,
        #"^розкажи (?:мені )?(?:про|о) (.+)$"#,
        #"^що ти знаєш про (.+)$"#,
        #"^інформаці[яюї] про (.+)$"#,
        #"^(?:поясни|визнач) (.+)$"#,
        // Greek
        #"^(?:ποιος|ποια|ποιο|τι) (?:είναι|ήταν|σημαίνει) (.+)$"#,
        #"^πού (?:είναι|βρίσκεται) (.+)$"#,
        #"^πες μου για (.+)$"#,
        #"^τι ξέρεις για (.+)$"#,
        #"^πληροφορίες για (.+)$"#,
        #"^εξήγησε (.+)$"#,
        // Japanese, Korean, Chinese: the subject comes first.
        #"^(.+?)(?:とは|って|は)(?:誰|だれ|何|なに|なん|どこ)(?:ですか|なの|だ)?[?？。]?$"#,
        #"^(.+?)(?:について|のこと)(?:を)?(?:教えて|説明して)(?:ください)?[。]?$"#,
        #"^(.+?)(?:은|는|이|가|란|이란)? ?(?:누구|뭐|무엇|어디)(?:야|예요|에요|인가요|입니까|니)?[?？]?$"#,
        #"^(.+?)에 대해 ?(?:알려|설명해|말해) ?(?:줘|주세요)?[.]?$"#,
        #"^(?:谁是|誰是|什么是|什麼是|邊個係|乜嘢係|咩係)(.+)$"#,
        #"^(.+?)(?:是|係)(?:谁|誰|什么|什麼|哪里|哪裡|在哪里|在哪裡|邊個|乜嘢|咩|邊度)(?:呢|呀|啊)?[?？]?$"#,
        #"^(?:跟我说说|跟我說說|介绍一下|介紹一下|关于|關於|讲讲|講講|说说|說說)(.+)$"#,
    ]

    /// Articles and the like in front of what is asked about.
    private static let leadingWords: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "the", "a", "an", "le", "la",
        "les", "un", "une", "el", "los", "las", "una", "il", "lo", "gli", "i", "o", "os", "as", "um", "uma", "about",
        "über", "eigentlich", "denn", "genau", "bitte", "please", "ο", "η", "το", "οι", "τα", "τον", "την", "του", "της",
    ]

    private static let trailingWords: Set<String> = [
        "bitte", "please", "eigentlich", "genau", "denn", "nochmal", "gewesen", "überhaupt", "exactly", "actually",
        "again", "пожалуйста", "будь", "ласка", "favore", "favor", "plaît",
    ]

    /// Words that point at something instead of naming it.
    private static let pointingWords: Set<String> = [
        "das", "dies", "dieses", "es", "los", "hier", "da", "dort", "er", "sie", "ihr", "du", "ich", "wir", "passiert",
        "this", "that", "it", "these", "those", "up", "here", "there", "he", "she", "you", "they", "going on", "your name",
        "dein name", "ça", "cela", "ceci", "esto", "eso", "questo", "quello", "isto", "isso", "это", "то", "це", "αυτό",
        "これ", "それ", "あれ", "이것", "그것", "这个", "這個", "那个", "那個", "呢個", "嗰個", "aigoodbye",
    ]

    // MARK: - The prompt

    /// The prompt for the model when a source was found: the question,
    /// the text to answer from, and the rule to answer from nothing else.
    /// In the answer's language, which a small model follows best.
    static func groundedPrompt(question: String, source: Source, text: String, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        let origin = (source.origin == .wikipedia ? phrases.fromWikipedia : phrases.fromPage)
            .replacingOccurrences(of: "{title}", with: source.title)
        return phrases.grounded
            .replacingOccurrences(of: "{origin}", with: origin)
            .replacingOccurrences(of: "{text}", with: text.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "{question}", with: question.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What the chat says instead of an answer when a lookup did not
    /// work, in the answer's language.
    static func message(for failure: Failure, language: AppLanguage) -> String {
        let phrases = Phrases.for(language)
        switch failure {
        case .off: return phrases.off
        case .nothingToLookUp: return phrases.nothingToLookUp
        case .notFound: return phrases.notFound
        case .unreachable: return phrases.unreachable
        case .refused: return phrases.refused
        case .tooLarge: return phrases.tooLarge
        case .notAPage: return phrases.notAPage
        }
    }

    // MARK: - For the Settings screen

    /// What the switch does, for the screen that offers it. Said before
    /// it is turned on, not in a policy nobody opens.
    enum Explanation {
        static var title: String { L10n.text("Online lookup") }
        static var summary: String { L10n.text("Lets the app look a term up on Wikipedia and read a link you send it.") }
        /// Said with the switch, before it is turned on: with it on, a
        /// lookup can also happen without the globe being chosen for a
        /// message, and a link can lead on to a site the user did not name.
        static var byItself: String { L10n.text("With it on, the app also looks up who or what something is by itself when the model does not know it, and a link may forward to another site, which then gets the request too.") }
        /// "Nothing here ever connects to the internet" stood here, which
        /// is not so with it off either: models are downloaded, and iCloud
        /// sync has a switch of its own.
        static var offByDefault: String { L10n.text("Off until you turn it on.") + " " + L10n.text("With it off, nothing is looked up online.") }
        static var whatIsSent: String { L10n.text("What is sent: the search words taken from your question, or the link itself. Never the chat, your files or anything else from this device.") }
        static var whoReceivesIt: String { L10n.text("Who receives it: wikipedia.org for a lookup, and the website of the link for a link.") }
        static var direct: String { L10n.text("It goes straight from this device to that site. No server of ours is in between, and no cookies or accounts are used.") }
        static var audit: String { L10n.text("Every request is listed in the Privacy Center with what it carried.") }

        /// All of it, in the order a screen shows it.
        static var paragraphs: [String] { [summary, byItself, offByDefault, whatIsSent, whoReceivesIt, direct, audit] }
    }
}
