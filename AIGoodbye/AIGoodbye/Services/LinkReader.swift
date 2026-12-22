//
//  LinkReader.swift
//  AIGoodbye
//
//  Reading the web page behind a link the user put in a message, when the
//  online lookup is switched on (`OnlineLookup`; off, nothing here
//  connects).
//
//  Asked "Fass mir https://... zusammen", a model that cannot open the
//  link writes a summary of what such a page might say. With the switch
//  on, the app fetches the page itself and hands over its words (through
//  `DocumentText.plainText(fromHTML:)`, the reader for saved pages).
//
//  A link in a message is text from anywhere: a pasted mail, a document.
//  So the app opens only what a browser's address bar would show to
//  anyone: http and https (plain http is asked for as https; iOS refuses
//  the other anyway), standard ports, no user name in the address, and
//  never this device or the local network, by name, by number, by the
//  address a name stands for, or by way of a redirect. Web pages only, two
//  megabytes at most, five redirects at most, nothing retried.
//

import Foundation

nonisolated enum LinkReader {

    struct Page: Equatable, Sendable {
        let title: String
        /// The page's words, without markup.
        let text: String
        /// Where the page was in the end, after redirects.
        let url: URL
        /// The text was longer than `maximumCharacters` and is cut.
        let shortened: Bool

        /// The reference for the chat to show under the answer.
        var source: OnlineLookup.Source {
            OnlineLookup.Source(title: title, url: url, quote: OnlineLookup.Source.shortened(text), origin: .webPage, licence: nil)
        }
    }

    static let maximumBytes = 2_000_000
    static let maximumCharacters = 20_000

    // MARK: - The link in a message

    /// The first http(s) link in `message`, as written ("www." counts as
    /// https). Nil when there is none.
    static func link(in message: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)(?<![a-z0-9])(?:https?://|www\.)[^\s<>"'「」（）]+"#) else { return nil }
        for match in regex.matches(in: message, range: NSRange(message.startIndex..., in: message)) {
            guard let range = Range(match.range, in: message) else { continue }
            var text = String(message[range])
            // The full stop or bracket of the sentence is not the link's.
            while let last = text.last, ".,;:!?)]}»”。，！？、".contains(last) {
                if last == ")", text.filter({ $0 == "(" }).count >= text.filter({ $0 == ")" }).count { break }
                text.removeLast()
            }
            if text.lowercased().hasPrefix("www.") { text = "https://" + text }
            if let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
               url.host() != nil {
                return url
            }
        }
        return nil
    }

    // MARK: - Reading

    /// The page behind `link` as plain text.
    ///
    /// - Throws: `OnlineLookup.Failure`. `.off` and `.refused` before the
    ///   first request mean nothing was sent.
    static func read(_ link: URL, defaults: UserDefaults = .standard,
                     transport: OnlineLookup.Transport = .live) async throws -> Page {
        guard OnlineLookup.isEnabled(in: defaults) else { throw OnlineLookup.Failure.off }
        guard let url = await opened(link, transport: transport) else { throw OnlineLookup.Failure.refused }
        let fetched = try await OnlineLookup.fetch(
            url, accept: "text/html,application/xhtml+xml;q=0.9", limit: maximumBytes,
            purpose: L10n.text("Reading a link you sent: \(url.absoluteString)"), transport: transport,
            redirect: { request in
                // Every hop is judged like the first link.
                guard let target = request.url, let next = await opened(target, transport: transport) else { return nil }
                var following = request
                following.url = next
                return following
            })
        guard (200...299).contains(fetched.response.statusCode) else { throw OnlineLookup.Failure.unreachable }
        let type = fetched.response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let final = fetched.response.url ?? url
        let data = fetched.data
        // Taking two megabytes of markup apart is work for a background
        // thread (see `DocumentText`), whoever asks.
        return try await Task.detached(priority: .userInitiated) {
            try page(from: data, contentType: type, url: final)
        }.value
    }

    /// The page in what a server sent.
    static func page(from data: Data, contentType type: String, url: URL) throws -> Page {
        let html = decoded(data, contentType: type)
        // "HTML only": by what the server says, or, when it says nothing,
        // by what arrived.
        let isPage = type.contains("text/html") || type.contains("application/xhtml")
            || (type.isEmpty && DocumentText.looksLikeWebPage(html))
        guard isPage else { throw OnlineLookup.Failure.notAPage }
        let words = DocumentText.plainText(fromHTML: html)
        guard !words.isEmpty else { throw OnlineLookup.Failure.notAPage }
        return Page(title: title(in: html) ?? url.host() ?? url.absoluteString,
                    text: String(words.prefix(maximumCharacters)), url: url,
                    shortened: words.count > maximumCharacters)
    }

    /// The address the app asks for `link`, or nil when it does not open
    /// it: https in place of http, and only a public host.
    static func opened(_ link: URL, transport: OnlineLookup.Transport) async -> URL? {
        guard isAllowed(link), var parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let host = link.host()?.lowercased() else { return nil }
        parts.scheme = "https"
        parts.port = nil
        // The fragment is the reader's place on the page; the server
        // never needs it.
        parts.fragment = nil
        guard let url = parts.url else { return nil }
        // A public name can stand for a private address ("router.example"
        // pointing at 192.168.0.1): ask before connecting.
        if address(host) == nil {
            let addresses = await transport.resolve(host)
            guard !addresses.contains(where: isPrivate(address:)) else { return nil }
        }
        return url
    }

    // MARK: - Which links

    /// Whether `url` is one the app opens at all, judged by how it is
    /// written: http or https, no user name, a standard port, and a host
    /// that is neither this device nor a name or number of the local
    /// network.
    static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user() == nil, url.password() == nil,
              var host = url.host()?.lowercased(), !host.isEmpty else { return false }
        if let port = url.port, port != 80, port != 443 { return false }
        while host.hasSuffix(".") { host.removeLast() }
        if let bytes = address(host) { return !isPrivate(bytes) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // "localhost", "router", "nas": one word is a name of the local
        // network.
        guard labels.count >= 2, !labels.contains(""), let last = labels.last else { return false }
        if localEndings.contains(last) || host.hasSuffix(".home.arpa") { return false }
        // "2130706433", "0x7f.0.0.1", "127.1": numbers a browser would
        // take for an address, written so that they do not look like one.
        if last.allSatisfy(\.isNumber) || last.hasPrefix("0x") { return false }
        return true
    }

    private static let localEndings: Set<String> = [
        "localhost", "local", "internal", "intranet", "lan", "home", "corp", "private", "test", "invalid", "onion",
    ]

    /// The bytes of an address written out ("192.168.0.1", "::1",
    /// "[fe80::1]"), or nil for a name.
    static func address(_ host: String) -> [UInt8]? {
        var text = host
        if text.hasPrefix("["), text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        // "fe80::1%en0": the part after the percent sign names a network
        // interface.
        if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
        var four = in_addr()
        if text.split(separator: ".", omittingEmptySubsequences: false).count == 4, inet_pton(AF_INET, text, &four) == 1 {
            return withUnsafeBytes(of: four) { Array($0) }
        }
        var sixteen = in6_addr()
        if text.contains(":"), inet_pton(AF_INET6, text, &sixteen) == 1 {
            return withUnsafeBytes(of: sixteen) { Array($0) }
        }
        return nil
    }

    static func isPrivate(address text: String) -> Bool {
        guard let bytes = address(text) else { return true }
        return isPrivate(bytes)
    }

    /// Whether an address is one of this device, the local network, or a
    /// range no public web page lives in.
    static func isPrivate(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 4 {
            let (a, b, c) = (bytes[0], bytes[1], bytes[2])
            switch a {
            case 0, 10, 127: return true
            case 100: return (64...127).contains(b)
            case 169: return b == 254
            case 172: return (16...31).contains(b)
            case 192: return b == 168 || (b == 0 && (c == 0 || c == 2))
            case 198: return b == 18 || b == 19 || (b == 51 && c == 100)
            case 203: return b == 0 && c == 113
            case 224...: return true
            default: return false
            }
        }
        guard bytes.count == 16 else { return true }
        // An IPv4 address inside an IPv6 one: "::ffff:192.168.0.1", and
        // 64:ff9b::/96, which a mobile network without IPv4 makes up for
        // public sites and must stay allowed.
        let mapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
        let translated = bytes[0] == 0x00 && bytes[1] == 0x64 && bytes[2] == 0xFF && bytes[3] == 0x9B
            && bytes[4..<12].allSatisfy { $0 == 0 }
        if mapped || translated { return isPrivate(Array(bytes[12..<16])) }
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        if bytes[0..<15].allSatisfy({ $0 == 0 }), bytes[15] == 1 { return true }
        // fc00::/7 (local), fe80::/10 (this link), ff00::/8 (multicast).
        if bytes[0] & 0xFE == 0xFC || (bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80) || bytes[0] == 0xFF { return true }
        return false
    }

    /// The addresses the system finds for a host name.
    static func addresses(of host: String) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
            defer { freeaddrinfo(first) }
            var found: [String] = []
            var entry: UnsafeMutablePointer<addrinfo>? = first
            while let current = entry {
                var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0,
                               NI_NUMERICHOST) == 0 {
                    found.append(String(cString: name))
                }
                entry = current.pointee.ai_next
            }
            return found
        }.value
    }

    // MARK: - The page

    /// The page as text: in the encoding the server names, or the page
    /// itself names, or UTF-8.
    static func decoded(_ data: Data, contentType: String) -> String {
        func encoding(named name: String) -> String.Encoding? {
            let code = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard code != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
        }
        func charset(in text: String) -> String? {
            guard let found = text.range(of: #"charset\s*=\s*["']?([A-Za-z0-9_\-]+)"#, options: [.regularExpression, .caseInsensitive])
            else { return nil }
            return text[found].split(whereSeparator: { $0 == "=" || $0 == "\"" || $0 == "'" || $0 == " " }).last.map(String.init)
        }
        var candidates: [String.Encoding] = []
        if let named = charset(in: contentType).flatMap(encoding(named:)) { candidates.append(named) }
        // A page says its encoding near the top, in plain ASCII.
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        if let named = charset(in: head).flatMap(encoding(named:)) { candidates.append(named) }
        candidates.append(.utf8)
        for candidate in candidates {
            if let text = String(data: data, encoding: candidate) { return text }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The page's own title.
    static func title(in html: String) -> String? {
        let patterns = [
            #"(?is)<title\b[^>]*>(.*?)</title\s*>"#,
            #"(?is)<meta\b[^>]*property\s*=\s*["']og:title["'][^>]*content\s*=\s*["']([^"']*)["']"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html) else { continue }
            let title = DocumentText.plainText(fromHTML: String(html[range]))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { return String(title.prefix(200)) }
        }
        return nil
    }
}
