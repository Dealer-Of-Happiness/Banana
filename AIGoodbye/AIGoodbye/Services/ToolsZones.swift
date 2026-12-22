//
//  ToolsZones.swift
//  AIGoodbye
//
//  Which time zone a place is in, for "Wie spät ist es in Tokio?"
//  (`Tools.Dates`).
//
//  The names come from the system, in every app language: each time
//  zone's own city as the language writes it ("Tokio", "Токио", "東京"),
//  and the countries that keep one time. Added by hand are the big cities
//  that are not a zone's own city (München, Peking, San Francisco).
//  Countries with several times (the U.S.A., Russia, Australia, Brazil)
//  are left out on purpose: "the time in Australia" has no one answer.
//

import Foundation

nonisolated extension Tools {

    enum Zones {

        struct Place: Equatable {
            /// The place as the answer's language writes it.
            let name: String
            let zone: TimeZone
        }

        /// Articles between "in" and the place: "in der Schweiz", "in the
        /// Netherlands".
        static let articles: Set<String> = [
            "der", "die", "das", "den", "dem", "the", "la", "le", "les", "el", "los", "las", "il", "lo", "gli", "o", "os",
            "as", "το", "τη", "την", "τον", "τις", "τα",
        ]

        /// The place `name` (as typed, in any app language), or nil when
        /// the app has no single time zone for it.
        static func place(named name: String, language: AppLanguage) -> Place? {
            let wanted = key(name)
            guard !wanted.isEmpty else { return nil }
            for candidate in [wanted] + inflections(of: wanted) {
                guard let entry = table[candidate], let zone = TimeZone(identifier: entry.zone) else { continue }
                let locale = Locale(identifier: language == .automatic ? "en" : language.rawValue)
                let shown: String
                switch entry.kind {
                case .city: shown = city(of: zone, locale: locale)
                case .country(let code): shown = locale.localizedString(forRegionCode: code) ?? entry.written
                case .listed: shown = entry.written
                }
                return Place(name: shown, zone: zone)
            }
            return nil
        }

        /// "UTC+9", "UTC+5:30", "UTC−5".
        static func offset(of zone: TimeZone, at date: Date) -> String {
            let seconds = zone.secondsFromGMT(for: date)
            guard seconds != 0 else { return "UTC" }
            let minutes = abs(seconds) / 60
            let hours = String(minutes / 60) + (minutes % 60 == 0 ? "" : String(format: ":%02d", minutes % 60))
            return "UTC" + (seconds < 0 ? "\u{2212}" : "+") + hours
        }

        /// Builds the table of places. See `Tools.prepare`.
        static func prepare() {
            _ = table.count
        }

        // MARK: - The table

        private struct Entry {
            enum Kind {
                case city
                case country(String)
                case listed
            }
            let zone: String
            let kind: Kind
            let written: String
        }

        /// A name as the table keys it: lower case, without accents, dots
        /// and hyphens ("São Paulo", "sao paulo"; "Нью-Йорк", "нью йорк").
        static func key(_ name: String) -> String {
            let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            let spaced = folded.map { $0 == "-" || $0 == "." || $0 == "'" || $0 == "," ? " " : $0 }
            return String(spaced).split(separator: " ").joined(separator: " ")
        }

        /// The name without the ending its sentence gave it: "in den
        /// Niederlanden", "в Москве", "у Києві".
        private static func inflections(of key: String) -> [String] {
            var forms: [String] = []
            func change(_ ending: String, _ replacements: String...) {
                guard key.hasSuffix(ending), key.count > ending.count + 1 else { return }
                let stem = String(key.dropLast(ending.count))
                forms += replacements.map { stem + $0 }
            }
            change("n", "")
            change("еви", "ив")
            change("єві", "ів")
            change("ові", "ів")
            change("ии", "ия")
            change("іі", "ія")
            change("е", "", "а", "я", "ь")
            change("и", "а", "я", "ь")
            change("і", "", "а", "я", "ь")
            change("α", "ας")
            change("η", "ης")
            return forms
        }

        private static func city(of zone: TimeZone, locale: Locale) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = zone
            // The pattern letter for a zone's own city ("exemplar city").
            formatter.dateFormat = "VVV"
            return formatter.string(from: Date(timeIntervalSince1970: 1_700_000_000))
        }

        private static let table: [String: Entry] = {
            var table: [String: Entry] = [:]
            func add(_ name: String, _ entry: Entry) {
                let folded = key(name)
                guard folded.count >= 2, table[folded] == nil else { return }
                table[folded] = entry
            }
            let locales = AppLanguage.allCases.filter { $0 != .automatic }.map { Locale(identifier: $0.rawValue) }
            let reference = Date(timeIntervalSince1970: 1_700_000_000)
            for locale in locales {
                let formatter = DateFormatter()
                formatter.locale = locale
                formatter.dateFormat = "VVV"
                for identifier in TimeZone.knownTimeZoneIdentifiers where identifier.contains("/") {
                    guard let zone = TimeZone(identifier: identifier) else { continue }
                    formatter.timeZone = zone
                    let name = formatter.string(from: reference)
                    add(name, Entry(zone: identifier, kind: .city, written: name))
                }
                for (code, zone) in countries {
                    guard let name = locale.localizedString(forRegionCode: code) else { continue }
                    add(name, Entry(zone: zone, kind: .country(code), written: name))
                }
            }
            for (zone, names) in listed {
                for name in names { add(name, Entry(zone: zone, kind: .listed, written: name)) }
            }
            return table
        }()

        /// Countries that keep one time, or whose other times are far
        /// overseas (France, the Netherlands, Denmark, Spain, Portugal,
        /// the United Kingdom: the mainland is meant).
        private static let countries: [(code: String, zone: String)] = [
            ("JP", "Asia/Tokyo"), ("DE", "Europe/Berlin"), ("FR", "Europe/Paris"), ("IT", "Europe/Rome"),
            ("GB", "Europe/London"), ("IE", "Europe/Dublin"), ("NL", "Europe/Amsterdam"), ("BE", "Europe/Brussels"),
            ("AT", "Europe/Vienna"), ("CH", "Europe/Zurich"), ("PL", "Europe/Warsaw"), ("CZ", "Europe/Prague"),
            ("SE", "Europe/Stockholm"), ("NO", "Europe/Oslo"), ("DK", "Europe/Copenhagen"), ("FI", "Europe/Helsinki"),
            ("GR", "Europe/Athens"), ("TR", "Europe/Istanbul"), ("UA", "Europe/Kiev"), ("HU", "Europe/Budapest"),
            ("RO", "Europe/Bucharest"), ("BG", "Europe/Sofia"), ("HR", "Europe/Zagreb"), ("RS", "Europe/Belgrade"),
            ("ES", "Europe/Madrid"), ("PT", "Europe/Lisbon"), ("IS", "Atlantic/Reykjavik"), ("IL", "Asia/Jerusalem"),
            ("EG", "Africa/Cairo"), ("ZA", "Africa/Johannesburg"), ("NG", "Africa/Lagos"), ("KE", "Africa/Nairobi"),
            ("MA", "Africa/Casablanca"), ("IN", "Asia/Kolkata"), ("CN", "Asia/Shanghai"), ("KR", "Asia/Seoul"),
            ("TH", "Asia/Bangkok"), ("VN", "Asia/Ho_Chi_Minh"), ("SG", "Asia/Singapore"), ("PH", "Asia/Manila"),
            ("MY", "Asia/Kuala_Lumpur"), ("PK", "Asia/Karachi"), ("BD", "Asia/Dhaka"), ("AE", "Asia/Dubai"),
            ("SA", "Asia/Riyadh"), ("IR", "Asia/Tehran"), ("IQ", "Asia/Baghdad"), ("NZ", "Pacific/Auckland"),
            ("AR", "America/Argentina/Buenos_Aires"), ("CO", "America/Bogota"), ("PE", "America/Lima"),
            ("VE", "America/Caracas"), ("CU", "America/Havana"), ("TW", "Asia/Taipei"), ("HK", "Asia/Hong_Kong"),
        ]

        /// Cities that are not their zone's own city, and everyday names
        /// of countries, as German and English write them.
        private static let listed: [(zone: String, names: [String])] = [
            ("Europe/Berlin", ["München", "Munich", "Muenchen", "Frankfurt", "Hamburg", "Köln", "Cologne", "Koeln",
                               "Stuttgart", "Düsseldorf", "Duesseldorf", "Leipzig", "Dresden", "Nürnberg", "Nuremberg",
                               "Hannover", "Bremen", "Lindau", "Konstanz"]),
            ("Europe/Vienna", ["Bregenz", "Salzburg", "Innsbruck", "Graz", "Linz"]),
            ("Europe/Zurich", ["Genf", "Geneva", "Genève", "Basel", "Bern", "Lausanne", "Luzern"]),
            ("Europe/Rome", ["Mailand", "Milan", "Milano", "Venedig", "Venice", "Venezia", "Florenz", "Florence", "Firenze",
                             "Neapel", "Naples", "Napoli", "Turin", "Torino"]),
            ("Europe/Madrid", ["Barcelona", "Sevilla", "Seville", "Valencia", "Mallorca", "Palma"]),
            ("Europe/Lisbon", ["Porto"]),
            ("Europe/Paris", ["Lyon", "Marseille", "Nizza", "Nice", "Toulouse", "Bordeaux", "Straßburg", "Strasbourg"]),
            ("Europe/London", ["Manchester", "Edinburgh", "Glasgow", "Liverpool", "Birmingham", "England", "Schottland",
                               "Scotland", "Wales", "Großbritannien", "Grossbritannien", "Great Britain", "Britain", "UK"]),
            ("Europe/Amsterdam", ["Rotterdam", "Den Haag", "The Hague", "Holland"]),
            ("Europe/Moscow", ["Sankt Petersburg", "St. Petersburg", "Saint Petersburg", "Санкт-Петербург", "Петербург"]),
            ("Europe/Warsaw", ["Krakau", "Krakow", "Kraków", "Danzig", "Gdansk"]),
            ("Europe/Istanbul", ["Ankara", "Antalya", "Izmir"]),
            // The zone's older name, which every system still knows.
            ("Europe/Kiev", ["Kiev", "Kyiv", "Kiew", "Odessa", "Odesa", "Lwiw", "Lviv", "Charkiw", "Kharkiv"]),
            ("America/New_York", ["Washington", "Washington D.C.", "Boston", "Miami", "Atlanta", "Philadelphia", "NYC",
                                  "New York City", "Orlando"]),
            ("America/Los_Angeles", ["San Francisco", "Seattle", "Las Vegas", "San Diego", "LA", "Portland", "Kalifornien",
                                     "California", "Silicon Valley"]),
            ("America/Chicago", ["Houston", "Dallas", "Austin", "New Orleans", "Minneapolis", "Texas"]),
            ("America/Denver", ["Salt Lake City"]),
            ("America/Toronto", ["Montreal", "Montréal", "Ottawa"]),
            ("America/Sao_Paulo", ["Rio de Janeiro", "Rio", "Brasília", "Brasilia"]),
            ("Asia/Shanghai", ["Peking", "Beijing", "Shenzhen", "Guangzhou", "Kanton", "Chengdu", "北京", "深圳", "广州",
                               "廣州", "ペキン", "베이징"]),
            ("Asia/Tokyo", ["Osaka", "Kyoto", "Kioto", "Yokohama", "大阪", "京都", "오사카"]),
            ("Asia/Kolkata", ["Mumbai", "Bombay", "Delhi", "Neu-Delhi", "New Delhi", "Bangalore", "Bengaluru", "Chennai",
                              "Hyderabad"]),
            ("Asia/Seoul", ["Korea", "Busan", "부산"]),
            ("Asia/Dubai", ["Abu Dhabi"]),
            ("Asia/Riyadh", ["Mekka", "Mecca", "Dschidda", "Jeddah"]),
            ("Asia/Jerusalem", ["Tel Aviv"]),
            ("Asia/Ho_Chi_Minh", ["Hanoi", "Saigon"]),
            ("Africa/Johannesburg", ["Kapstadt", "Cape Town", "Pretoria"]),
            ("Australia/Sydney", ["Canberra"]),
            ("Pacific/Auckland", ["Wellington"]),
            ("UTC", ["UTC", "GMT"]),
        ]
    }
}
