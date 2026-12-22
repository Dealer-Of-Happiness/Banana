//
//  OnlineLookupTests.swift
//  AIGoodbyeTests
//
//  The opt-in online lookup (`OnlineLookup`, `LinkReader`): that nothing
//  is sent while it is off, what is sent when it is on, which links are
//  refused, and what the Privacy Center gets to show. Every request here
//  is answered by a stub; the one test that talks to wikipedia.org for
//  real is at the end and runs only when asked for.
//

import Testing
import Foundation
@testable import AIGoodbye

/// Answers every request of a session from a table, and remembers what
/// was asked. Nothing reaches the network: a request the table does not
/// know fails as an unknown host.
final class LookupStub: URLProtocol, @unchecked Sendable {

    struct Answer {
        var status = 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        var body = Data()
        /// Answer with a redirect to this address instead.
        var redirect: String?

        static func json(_ text: String) -> Answer { Answer(body: Data(text.utf8)) }
        static func page(_ html: String, type: String = "text/html; charset=utf-8") -> Answer {
            Answer(headers: ["Content-Type": type], body: Data(html.utf8))
        }
        static func redirect(to address: String) -> Answer {
            Answer(status: 302, headers: ["Location": address], redirect: address)
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: Answer] = [:]
    nonisolated(unsafe) private static var asked: [URLRequest] = []

    static func reset(_ table: [String: Answer] = [:]) {
        lock.lock()
        answers = table
        asked = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    static var addresses: [String] { requests.compactMap { $0.url?.absoluteString } }

    /// A session whose every request ends here. The stub stands alone
    /// behind the app's log: put after the system's own handlers it is
    /// never asked, and the requests go out for real.
    static func transport(resolving addresses: [String: [String]] = [:]) -> OnlineLookup.Transport {
        let configuration = OnlineLookup.Transport.configuration()
        configuration.protocolClasses = [LoggingURLProtocol.self, LookupStub.self]
        return OnlineLookup.Transport(session: URLSession(configuration: configuration),
                                      resolve: { host in addresses[host] ?? ["93.184.216.34"] })
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.asked.append(request)
        let answer = request.url.flatMap { Self.answers[$0.absoluteString] }
        Self.lock.unlock()
        guard let url = request.url, let answer,
              let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if let target = answer.redirect.flatMap(URL.init(string:)) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// One at a time: the stub's table is shared.
@Suite(.serialized)
final class OnlineLookupTests {

    private var suites: [String] = []

    /// Settings of their own, so that no test turns the real switch.
    private func settings(on: Bool) -> UserDefaults {
        let name = "aig-lookup-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        suites.append(name)
        if on { OnlineLookup.setEnabled(true, in: defaults) }
        return defaults
    }

    /// Nothing of a test's settings stays behind.
    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    private let search = "https://de.wikipedia.org/w/rest.php/v1/search/page?q=Lindau&limit=3"
    private let englishSearch = "https://en.wikipedia.org/w/rest.php/v1/search/page?q=Lindau&limit=3"
    private let twoHits = #"{"pages":[{"id":1,"key":"Lindau","title":"Lindau","excerpt":"x","description":"Begriffsklärung"},{"id":2,"key":"Lindau_(Bodensee)","title":"Lindau (Bodensee)","excerpt":"y","description":"Stadt in Bayern"}]}"#
    private let meanings = #"{"type":"disambiguation","title":"Lindau","extract":"Lindau steht für:"}"#
    private let town = #"{"type":"standard","title":"Lindau (Bodensee)","displaytitle":"Lindau (Bodensee)","lang":"de","extract":"Lindau (Bodensee) ist eine Große Kreisstadt am Bodensee.","content_urls":{"desktop":{"page":"https://de.wikipedia.org/wiki/Lindau_(Bodensee)"}}}"#

    // MARK: - The switch

    @Test func offByDefaultAndNothingIsSent() async {
        LookupStub.reset([search: .json(twoHits)])
        let defaults = settings(on: false)
        #expect(!OnlineLookup.isEnabled(in: defaults))
        #expect(OnlineLookup.enabledKey == "online_lookup_enabled")
        await #expect(throws: OnlineLookup.Failure.off) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: defaults, transport: LookupStub.transport())
        }
        await #expect(throws: OnlineLookup.Failure.off) {
            try await LinkReader.read(URL(string: "https://example.org/seite")!, defaults: defaults, transport: LookupStub.transport())
        }
        #expect(LookupStub.requests.isEmpty)
    }

    @Test func nothingToLookUpSendsNothing() async {
        LookupStub.reset()
        await #expect(throws: OnlineLookup.Failure.nothingToLookUp) {
            try await OnlineLookup.article(for: "Was ist 17 mal 23?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
        #expect(LookupStub.requests.isEmpty)
    }

    // MARK: - Wikipedia

    @Test func articleInTheQuestionsLanguage() async throws {
        LookupStub.reset([
            search: .json(twoHits),
            "https://de.wikipedia.org/api/rest_v1/page/summary/Lindau": .json(meanings),
            "https://de.wikipedia.org/api/rest_v1/page/summary/Lindau_(Bodensee)": .json(town),
        ])
        let article = try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                                     transport: LookupStub.transport())
        #expect(article.title == "Lindau (Bodensee)")
        #expect(article.extract == "Lindau (Bodensee) ist eine Große Kreisstadt am Bodensee.")
        #expect(article.url.absoluteString == "https://de.wikipedia.org/wiki/Lindau_(Bodensee)")
        #expect(article.edition == "de")
        // One search, then the list of meanings, then the town. Nothing twice.
        #expect(LookupStub.addresses == [
            search,
            "https://de.wikipedia.org/api/rest_v1/page/summary/Lindau",
            "https://de.wikipedia.org/api/rest_v1/page/summary/Lindau_(Bodensee)",
        ])
        for request in LookupStub.requests {
            #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("AiGoodbye/") == true)
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
        }
    }

    @Test func fallsBackToEnglish() async throws {
        let english = #"{"type":"standard","title":"Lindau","extract":"Lindau is a major town and island on the eastern side of Lake Constance.","content_urls":{"desktop":{"page":"https://en.wikipedia.org/wiki/Lindau"}}}"#
        LookupStub.reset([
            search: .json(#"{"pages":[]}"#),
            englishSearch: .json(#"{"pages":[{"id":5,"key":"Lindau","title":"Lindau"}]}"#),
            "https://en.wikipedia.org/api/rest_v1/page/summary/Lindau": .json(english),
        ])
        let article = try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                                     transport: LookupStub.transport())
        #expect(article.edition == "en")
        #expect(article.url.host() == "en.wikipedia.org")
        #expect(LookupStub.addresses.count == 3)
    }

    @Test func noArticleAnywhere() async {
        LookupStub.reset([search: .json(#"{"pages":[]}"#), englishSearch: .json(#"{"pages":[]}"#)])
        await #expect(throws: OnlineLookup.Failure.notFound) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
        #expect(LookupStub.addresses == [search, englishSearch])
    }

    @Test func aFailureIsNotRetried() async {
        LookupStub.reset([search: LookupStub.Answer(status: 503)])
        await #expect(throws: OnlineLookup.Failure.unreachable) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
        // Not asked again, and English not tried: the site is down, not
        // the article missing.
        #expect(LookupStub.addresses == [search])
        LookupStub.reset()
        await #expect(throws: OnlineLookup.Failure.unreachable) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
        #expect(LookupStub.addresses == [search])
    }

    @Test func anAnswerTooLargeIsCutOff() async {
        LookupStub.reset([search: LookupStub.Answer(body: Data(repeating: 0x20, count: 250_000))])
        await #expect(throws: OnlineLookup.Failure.tooLarge) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
    }

    @Test func aRedirectAwayFromWikipediaIsNotFollowed() async {
        LookupStub.reset([
            search: .redirect(to: "https://example.org/elsewhere"),
            "https://example.org/elsewhere": .json(twoHits),
        ])
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: settings(on: true),
                                           transport: LookupStub.transport())
        }
        #expect(LookupStub.addresses == [search])
    }

    @Test func chineseAsksForItsScript() async throws {
        let hit = #"{"pages":[{"id":1,"key":"林道","title":"林道"}]}"#
        let page = #"{"type":"standard","title":"林道","extract":"林道是博登湖東岸的城市。","content_urls":{"desktop":{"page":"https://zh.wikipedia.org/wiki/%E6%9E%97%E9%81%93"}}}"#
        LookupStub.reset([
            "https://zh.wikipedia.org/w/rest.php/v1/search/page?q=%E6%9E%97%E9%81%93&limit=3": .json(hit),
            "https://zh.wikipedia.org/api/rest_v1/page/summary/%E6%9E%97%E9%81%93": .json(page),
        ])
        let article = try await OnlineLookup.article(for: "林道係邊度？", language: .cantonese, defaults: settings(on: true),
                                                     transport: LookupStub.transport())
        #expect(article.title == "林道")
        #expect(article.edition == "zh")
        #expect(LookupStub.requests.allSatisfy { $0.value(forHTTPHeaderField: "Accept-Language") == "zh-hk" })
        #expect(OnlineLookup.edition(for: .mandarin).variant == "zh-cn")
        #expect(OnlineLookup.edition(for: .portuguese).host == "pt.wikipedia.org")
        #expect(OnlineLookup.edition(for: .ukrainian).host == "uk.wikipedia.org")
    }

    @Test func summariesThatAreNoArticle() {
        let edition = OnlineLookup.edition(for: .german)
        #expect(OnlineLookup.article(fromSummary: Data(meanings.utf8), edition: edition) == nil)
        #expect(OnlineLookup.article(fromSummary: Data(#"{"type":"standard","title":"Leer","extract":"  "}"#.utf8), edition: edition) == nil)
        #expect(OnlineLookup.article(fromSummary: Data("<html>".utf8), edition: edition) == nil)
        // A page address that is not Wikipedia's is not passed on.
        let foreign = #"{"type":"standard","title":"X","extract":"Text.","content_urls":{"desktop":{"page":"https://example.org/x"}}}"#
        #expect(OnlineLookup.article(fromSummary: Data(foreign.utf8), edition: edition) == nil)
        // Without one, the address is built from the title.
        let bare = #"{"type":"standard","title":"Lindau (Bodensee)","extract":"Text."}"#
        #expect(OnlineLookup.article(fromSummary: Data(bare.utf8), edition: edition)?.url.absoluteString
                == "https://de.wikipedia.org/wiki/Lindau_(Bodensee)")
        #expect(OnlineLookup.pageKeys(inSearchResult: Data(twoHits.utf8)) == ["Lindau", "Lindau_(Bodensee)"])
        #expect(OnlineLookup.pageKeys(inSearchResult: Data("no json".utf8)).isEmpty)
    }

    // MARK: - What the Privacy Center shows

    @Test func everyRequestIsInTheLog() async throws {
        LookupStub.reset([
            search: .json(#"{"pages":[{"id":2,"key":"Lindau_(Bodensee)","title":"Lindau (Bodensee)"}]}"#),
            "https://de.wikipedia.org/api/rest_v1/page/summary/Lindau_(Bodensee)": .json(town),
            "https://example.org/seite": .page("<html><body><p>Hallo</p></body></html>"),
        ])
        let defaults = settings(on: true)
        _ = try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: defaults, transport: LookupStub.transport())
        _ = try await LinkReader.read(URL(string: "https://example.org/seite")!, defaults: defaults, transport: LookupStub.transport())
        // The log is written on the main actor a moment after the request.
        var purposes: [String] = []
        for _ in 0..<50 {
            purposes = await MainActor.run { NetworkAudit.shared.events.map { $0.host + ": " + $0.purpose } }
            if purposes.contains(where: { $0.hasPrefix("example.org") }) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(purposes.contains("de.wikipedia.org: " + L10n.text("Wikipedia search: \("Lindau")")))
        #expect(purposes.contains("de.wikipedia.org: " + L10n.text("Wikipedia article: \("Lindau_(Bodensee)")")))
        #expect(purposes.contains("example.org: " + L10n.text("Reading a link you sent: \("https://example.org/seite")")))
    }

    @Test func aStatedPurposeStaysInsideTheApp() {
        var request = URLRequest(url: URL(string: "https://de.wikipedia.org/")!)
        #expect(NetworkAudit.statedPurpose(of: request) == nil)
        NetworkAudit.describe(&request, as: "Wikipedia search: Lindau")
        #expect(NetworkAudit.statedPurpose(of: request) == "Wikipedia search: Lindau")
        // Not a header: it is not part of what is sent.
        #expect(request.allHTTPHeaderFields?.values.contains { $0.contains("Lindau") } != true)
    }

    // MARK: - The search words

    @Test func searchWordsAreWhatTheQuestionIsAbout() {
        let cases: [(String, String?)] = [
            ("Wer ist Jonas von Halden?", "Jonas von Halden"), ("Was ist ein Schwarzes Loch?", "Schwarzes Loch"),
            ("Erzähl mir etwas über den Eiffelturm", "Eiffelturm"), ("Wo liegt Lindau?", "Lindau"),
            ("Info über Jonas von Halden bitte", "Jonas von Halden"), ("Kennst du Mara Lindqvist?", "Mara Lindqvist"),
            ("Schlag bitte Konstanz nach", "Konstanz"), ("[cv.pdf] Wer ist Jonas von Halden?", "Jonas von Halden"),
            ("Lindau", "Lindau"), ("Who was Ada Lovelace?", "Ada Lovelace"),
            ("tell me about the Eiffel Tower please", "Eiffel Tower"), ("what does serendipity mean", "serendipity"),
            ("Qui est Marie Curie ?", "Marie Curie"), ("¿Quién fue Simón Bolívar?", "Simón Bolívar"),
            ("Chi era Leonardo da Vinci?", "Leonardo da Vinci"), ("Quem foi Santos Dumont?", "Santos Dumont"),
            ("Кто такой Юрий Гагарин?", "Юрий Гагарин"), ("Хто такий Тарас Шевченко?", "Тарас Шевченко"),
            ("Ποιος ήταν ο Αριστοτέλης;", "Αριστοτέλης"), ("アインシュタインとは誰ですか？", "アインシュタイン"),
            ("아인슈타인은 누구야?", "아인슈타인"), ("谁是爱因斯坦？", "爱因斯坦"), ("爱因斯坦是谁？", "爱因斯坦"),
            ("愛因斯坦係邊個？", "愛因斯坦"),
            // What the app answers itself, and what names nothing.
            ("Was ist 17 mal 23?", nil), ("Wer bin ich?", nil), ("Was ist das?", nil), ("Was ist los?", nil),
            ("Wann ist Ostern?", nil), ("what's up", nil), ("Welcher Tag ist heute?", nil),
            ("Schreib mir ein Gedicht über den Herbst und die Liebe", nil), ("", nil),
        ]
        for (question, words) in cases {
            #expect(OnlineLookup.searchWords(for: question) == words, "\(question)")
        }
    }

    @Test func aLinkInTheQuestionIsNotSearchedFor() {
        #expect(OnlineLookup.searchWords(for: "Was ist https://example.org/geheim?token=abc") == nil)
        #expect(OnlineLookup.searchWords(for: "Wer ist Jonas von Halden? https://example.org/x") == "Jonas von Halden")
    }

    // MARK: - Prompt and source

    @Test func groundedPromptInEveryLanguage() {
        let article = OnlineLookup.Article(title: "Lindau (Bodensee)", extract: "Lindau ist eine Stadt am Bodensee.",
                                           url: URL(string: "https://de.wikipedia.org/wiki/Lindau_(Bodensee)")!, edition: "de")
        for language in AppLanguage.allCases where language != .automatic {
            #expect(OnlineLookup.phrases[language] != nil, "\(language)")
            let source = article.source(language: language)
            let prompt = OnlineLookup.groundedPrompt(question: "Wo liegt Lindau?", source: source, text: article.extract,
                                                     language: language)
            #expect(prompt.contains("Lindau ist eine Stadt am Bodensee."), "\(language)")
            #expect(prompt.contains("Wo liegt Lindau?"), "\(language)")
            #expect(prompt.contains("Lindau (Bodensee)"), "\(language)")
            #expect(!prompt.contains("{"), "\(language)")
            let line = source.line(language: language)
            #expect(line.contains("https://de.wikipedia.org/wiki/Lindau_(Bodensee)"), "\(language)")
            #expect(line.contains("CC BY-SA 4.0"), "\(language)")
            #expect(!line.contains("{"), "\(language)")
            for failure in [OnlineLookup.Failure.off, .nothingToLookUp, .notFound, .unreachable, .refused, .tooLarge, .notAPage] {
                let message = OnlineLookup.message(for: failure, language: language)
                #expect(!message.isEmpty, "\(language)")
                #expect(!message.contains("\u{2014}") && !message.contains("\u{2013}"), "\(language)")
            }
        }
    }

    @Test func germanPromptAndSourceLine() {
        let article = OnlineLookup.Article(title: "Lindau (Bodensee)", extract: "Lindau ist eine Stadt am Bodensee.",
                                           url: URL(string: "https://de.wikipedia.org/wiki/Lindau_(Bodensee)")!, edition: "de")
        let source = article.source(language: .german)
        #expect(source.origin == .wikipedia)
        #expect(source.quote == "Lindau ist eine Stadt am Bodensee.")
        #expect(OnlineLookup.groundedPrompt(question: "Wo liegt Lindau?", source: source, text: article.extract, language: .german) == """
        Beantworte die Frage nur mit dem folgenden Text. Er stammt aus dem Wikipedia-Artikel „Lindau (Bodensee)“. Wenn die Antwort nicht im Text steht, sag, dass sie dort nicht steht, und ergänze nichts aus eigenem Wissen.

        Text:
        Lindau ist eine Stadt am Bodensee.

        Frage: Wo liegt Lindau?
        """)
        #expect(source.line(language: .german)
                == "Quelle: Wikipedia, „Lindau (Bodensee)“ (https://de.wikipedia.org/wiki/Lindau_(Bodensee)). Text aus Wikipedia, Lizenz CC BY-SA 4.0.")
        let long = String(repeating: "Wort ", count: 200)
        let quote = OnlineLookup.Source.shortened(long)
        #expect(quote.count <= 282)
        #expect(quote.hasSuffix("Wort …"))
    }

    @Test func settingsTextSaysWhatIsSentAndToWhom() {
        let text = OnlineLookup.Explanation.paragraphs.joined(separator: " ")
        #expect(OnlineLookup.Explanation.paragraphs.count == 6)
        #expect(!OnlineLookup.Explanation.title.isEmpty)
        #expect(OnlineLookup.Explanation.whoReceivesIt.contains("wikipedia.org"))
        #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"))
    }

    // MARK: - Links

    @Test func theLinkInAMessage() {
        #expect(LinkReader.link(in: "Fass mir bitte https://example.org/artikel?id=5 zusammen.")?.absoluteString
                == "https://example.org/artikel?id=5")
        #expect(LinkReader.link(in: "siehe (www.example.org/a_(b)).")?.absoluteString == "https://www.example.org/a_(b)")
        #expect(LinkReader.link(in: "Lies http://example.org, bitte")?.absoluteString == "http://example.org")
        #expect(LinkReader.link(in: "请看https://example.org/页面。")?.host() == "example.org")
        #expect(LinkReader.link(in: "kein Link hier, nur example.org") == nil)
        #expect(LinkReader.link(in: "ftp://example.org/datei und mailto:jonas@example.org") == nil)
    }

    @Test func linksTheAppDoesNotOpen() {
        let allowed = ["https://example.org/a", "http://example.org", "https://example.org./", "https://8.8.8.8/",
                       "https://[2001:4860:4860::8888]/", "https://example.org:443/x", "https://de.wikipedia.org/wiki/Lindau"]
        for address in allowed {
            #expect(LinkReader.isAllowed(URL(string: address)!), "\(address)")
        }
        let refused = ["ftp://example.org", "file:///etc/passwd", "javascript:alert(1)", "https://localhost/x",
                       "https://192.168.1.1/", "https://10.0.0.1", "https://172.16.5.4/", "https://169.254.169.254/latest",
                       "https://127.0.0.1:8080", "https://100.64.0.1/", "https://0.0.0.0/", "https://[::1]/", "https://[fe80::1]/",
                       "https://[fd00::1]/", "https://[::ffff:192.168.0.1]/", "https://router/", "https://nas.local/",
                       "https://drucker.fritz.box.lan/", "https://intranet.corp/", "https://2130706433/", "https://0x7f.0.0.1/",
                       "https://127.1/", "https://user:pw@example.org/", "https://example.org:8443/", "https://example.org:22/"]
        for address in refused {
            #expect(!LinkReader.isAllowed(URL(string: address)!), "\(address)")
        }
        #expect(LinkReader.isPrivate(address: "192.168.0.10"))
        #expect(LinkReader.isPrivate(address: "::1"))
        #expect(LinkReader.isPrivate(address: "not an address"))
        #expect(!LinkReader.isPrivate(address: "93.184.216.34"))
        // What a mobile network without IPv4 makes of a public address.
        #expect(!LinkReader.isPrivate(address: "64:ff9b::5db8:d822"))
        #expect(LinkReader.isPrivate(address: "64:ff9b::c0a8:1"))
    }

    @Test func readsAPage() async throws {
        let html = """
        <!DOCTYPE html><html><head><title>Der Titel &amp; mehr</title><style>p{color:red}</style>
        <script>track()</script></head><body><h1>Hallo</h1><p>Erster Absatz über Lindau.</p></body></html>
        """
        LookupStub.reset(["https://example.org/seite": .page(html)])
        // Asked for as https, without the place on the page.
        let page = try await LinkReader.read(URL(string: "http://example.org/seite#abschnitt")!, defaults: settings(on: true),
                                             transport: LookupStub.transport())
        #expect(page.title == "Der Titel & mehr")
        #expect(page.text == "Hallo\n\nErster Absatz über Lindau.")
        #expect(page.url.absoluteString == "https://example.org/seite")
        #expect(!page.shortened)
        #expect(LookupStub.addresses == ["https://example.org/seite"])
        let request = try #require(LookupStub.requests.first)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == nil)
        #expect(request.value(forHTTPHeaderField: "Referer") == nil)
        let source = page.source
        #expect(source.origin == .webPage)
        #expect(source.licence == nil)
        #expect(source.line(language: .german) == "Quelle: „Der Titel & mehr“ (https://example.org/seite).")
        let prompt = OnlineLookup.groundedPrompt(question: "Worum geht es?", source: source, text: page.text, language: .german)
        #expect(prompt.contains("der Webseite „Der Titel & mehr“"))
    }

    @Test func followsARedirectToAPublicPage() async throws {
        LookupStub.reset([
            "https://example.org/kurz": .redirect(to: "http://www.example.org/lang"),
            "https://www.example.org/lang": .page("<html><head><title>Ziel</title></head><body><p>Da.</p></body></html>"),
        ])
        let page = try await LinkReader.read(URL(string: "https://example.org/kurz")!, defaults: settings(on: true),
                                             transport: LookupStub.transport())
        #expect(page.title == "Ziel")
        #expect(page.url.absoluteString == "https://www.example.org/lang")
        #expect(LookupStub.addresses == ["https://example.org/kurz", "https://www.example.org/lang"])
    }

    @Test func aRedirectIntoTheLocalNetworkIsRefused() async {
        LookupStub.reset([
            "https://example.org/falle": .redirect(to: "http://192.168.1.1/admin"),
            "https://192.168.1.1/admin": .page("<html><body>Router</body></html>"),
            "https://example.org/kreis": .redirect(to: "https://example.org/kreis"),
        ])
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await LinkReader.read(URL(string: "https://example.org/falle")!, defaults: settings(on: true),
                                      transport: LookupStub.transport())
        }
        #expect(LookupStub.addresses == ["https://example.org/falle"])
        // Round in a circle: five redirects and no more.
        LookupStub.reset(["https://example.org/kreis": .redirect(to: "https://example.org/kreis")])
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await LinkReader.read(URL(string: "https://example.org/kreis")!, defaults: settings(on: true),
                                      transport: LookupStub.transport())
        }
        #expect(LookupStub.addresses.count == 6)
    }

    @Test func aNameThatLeadsIntoTheLocalNetworkIsRefused() async {
        LookupStub.reset(["https://intern.example.org/": .page("<html><body>Intern</body></html>")])
        let transport = LookupStub.transport(resolving: ["intern.example.org": ["192.168.1.5"]])
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await LinkReader.read(URL(string: "https://intern.example.org/")!, defaults: settings(on: true), transport: transport)
        }
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await LinkReader.read(URL(string: "https://192.168.1.1/")!, defaults: settings(on: true), transport: transport)
        }
        await #expect(throws: OnlineLookup.Failure.refused) {
            try await LinkReader.read(URL(string: "ftp://example.org/datei")!, defaults: settings(on: true), transport: transport)
        }
        #expect(LookupStub.requests.isEmpty)
    }

    @Test func onlyWebPagesAndNotTooLarge() async {
        LookupStub.reset([
            "https://example.org/datei.pdf": LookupStub.Answer(headers: ["Content-Type": "application/pdf"], body: Data("%PDF-1.7".utf8)),
            "https://example.org/gross": .page(String(repeating: "A", count: LinkReader.maximumBytes + 10)),
            "https://example.org/weg": LookupStub.Answer(status: 404, headers: ["Content-Type": "text/html"], body: Data("<html><body>Nichts</body></html>".utf8)),
            "https://example.org/leer": .page("<html><head><title>Leer</title></head><body><script>x()</script></body></html>"),
        ])
        let defaults = settings(on: true)
        await #expect(throws: OnlineLookup.Failure.notAPage) {
            try await LinkReader.read(URL(string: "https://example.org/datei.pdf")!, defaults: defaults, transport: LookupStub.transport())
        }
        await #expect(throws: OnlineLookup.Failure.tooLarge) {
            try await LinkReader.read(URL(string: "https://example.org/gross")!, defaults: defaults, transport: LookupStub.transport())
        }
        await #expect(throws: OnlineLookup.Failure.unreachable) {
            try await LinkReader.read(URL(string: "https://example.org/weg")!, defaults: defaults, transport: LookupStub.transport())
        }
        await #expect(throws: OnlineLookup.Failure.notAPage) {
            try await LinkReader.read(URL(string: "https://example.org/leer")!, defaults: defaults, transport: LookupStub.transport())
        }
    }

    @Test func pagesInOtherEncodingsAndLongPages() throws {
        // "Grüße" in Windows-1252, named by the server.
        let latin = Data([0x3C, 0x70, 0x3E, 0x47, 0x72, 0xFC, 0xDF, 0x65, 0x3C, 0x2F, 0x70, 0x3E])
        let url = URL(string: "https://example.org/x")!
        #expect(try LinkReader.page(from: latin, contentType: "text/html; charset=windows-1252", url: url).text == "Grüße")
        // Named by the page itself.
        var declared = Data("<html><head><meta charset=\"iso-8859-1\"></head><body><p>".utf8)
        declared.append(contentsOf: [0x47, 0x72, 0xFC, 0xDF, 0x65])
        declared.append(Data("</p></body></html>".utf8))
        #expect(try LinkReader.page(from: declared, contentType: "text/html", url: url).text == "Grüße")
        // No title: the host stands in.
        #expect(try LinkReader.page(from: Data("<html><body><p>Text</p></body></html>".utf8), contentType: "text/html", url: url).title == "example.org")
        let long = "<html><body><p>" + String(repeating: "Wort ", count: 6000) + "</p></body></html>"
        let page = try LinkReader.page(from: Data(long.utf8), contentType: "text/html", url: url)
        #expect(page.shortened)
        #expect(page.text.count == LinkReader.maximumCharacters)
        #expect(LinkReader.title(in: "<html><head><meta property=\"og:title\" content=\"Aus dem Meta-Tag\"></head></html>") == "Aus dem Meta-Tag")
    }
}

/// A real lookup on wikipedia.org. Opt-in (TEST_RUNNER_AIG_NETWORK_TESTS=1),
/// so the regular suite never touches the network.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["AIG_NETWORK_TESTS"] == "1"))
struct OnlineLookupNetworkTests {

    /// Wikimedia's search and summary answers in the shape the app reads:
    /// a town everyone agrees on, in German.
    @Test func wikipediaAnswersALookup() async throws {
        let name = "aig-lookup-live-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        OnlineLookup.setEnabled(true, in: defaults)
        let article = try await OnlineLookup.article(for: "Wo liegt Lindau?", language: .german, defaults: defaults)
        #expect(article.edition == "de")
        #expect(article.title.contains("Lindau"))
        #expect(article.extract.contains("Bodensee"))
        #expect(article.url.host() == "de.wikipedia.org")
    }
}
