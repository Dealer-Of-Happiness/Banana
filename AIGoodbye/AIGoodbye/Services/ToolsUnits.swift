//
//  ToolsUnits.swift
//  AIGoodbye
//
//  Unit conversions, done by Foundation's `Measurement` instead of from a
//  model's memory: length, mass, temperature, volume, speed, area, data
//  size and time.
//
//  "Wie viel sind 5 Meilen in Kilometern?", "100 °F in °C", "how many
//  feet are 2 metres", "5英里等于多少公里". The units are found by their
//  signs and by their names, which come from the system in every app
//  language and are listed by hand where German and English say more
//  ("Pfund", "lbs", "qm"). A sign that stands for two units ("m" before
//  "in h" would be minutes, "oz" before "in ml" fluid ounces) is read as
//  the one that can be converted into the other unit.
//
//  American and British measures share names. "gallon", "pint", "cup"
//  and "fluid ounce" are the American ones here, and the answer says so.
//

import Foundation

nonisolated extension Tools {

    enum Units {

        static func result(for query: Query) -> ToolResult? {
            guard let found = conversion(in: query.text, style: query.numbers) else { return nil }
            guard let converted = convert(found.value, from: found.from.defined ?? found.from.unit,
                                          to: found.to.defined ?? found.to.unit), converted.isFinite else { return nil }
            let language = query.language
            let shown = rounded(converted)
            let fromText = written(found.value, found.from, digits: found.digits, language: language)
            let toText = written(shown.value, found.to, digits: shown.digits, language: language)
            let rest = String(query.text[..<found.range.lowerBound]) + " " + String(query.text[found.range.upperBound...])
            return ToolResult(
                tool: .units,
                input: plain(found.value, digits: found.digits) + " " + found.from.unit.symbol + " → " + found.to.unit.symbol,
                sentence: fromText + (shown.rounded ? " ≈ " : " = ") + toText + Tools.fullStop(language),
                answersWholeQuestion: Tools.isOnlyFiller(Tools.replacing(connectives, in: rest, with: " ")),
                isError: false, language: language)
        }

        /// Words of a conversion question that ask for nothing more.
        private static let connectives = Tools.compiled(
            #"(?<![\p{L}])(umrechnen|umgerechnet|umwandeln|convert|converted|conversion|convertir|convertis|convierte|converti|converta|переведи|перевести|μετάτρεψε|wie ?viele?|how many|how much|combien|cu[aá]nt[oa]s?|quant[ieoa]s?|сколько|скільки|πόσ[α-ω]+|rechne|wandle|um|bitte|please)(?![\p{L}])|換算|换算|轉換|转换|変換|변환|多少|幾多"#)

        // MARK: - The catalogue

        enum Kind {
            case length, mass, temperature, volume, speed, area, data, time
        }

        /// `@unchecked`: Foundation's units are immutable but not declared
        /// `Sendable`.
        struct Measure: @unchecked Sendable {
            let unit: Dimension
            let kind: Kind
            /// Signs and names by hand, lower case. The system's names in
            /// every app language are added to them (`names`).
            let listed: [String]
            /// An American measure with a British namesake.
            var american = false
            /// A span of time `UnitDuration` has no unit for.
            var days: Double?
            /// The unit with its defined size, where Foundation keeps six
            /// digits of it: a pound is 0.45359237 kg and Foundation's is
            /// 0.453592, which made 70 kg 154.3237 lb instead of 154.3236.
            /// Converted with this one, named by the other.
            var defined: Dimension?
        }

        private static let day = UnitDuration(symbol: "d", converter: UnitConverterLinear(coefficient: 86_400))
        private static let week = UnitDuration(symbol: "wk", converter: UnitConverterLinear(coefficient: 604_800))

        private static func mass(_ kilograms: Double) -> UnitMass {
            UnitMass(symbol: "", converter: UnitConverterLinear(coefficient: kilograms))
        }

        private static func volume(_ liters: Double) -> UnitVolume {
            UnitVolume(symbol: "", converter: UnitConverterLinear(coefficient: liters))
        }

        private static func speed(_ metersPerSecond: Double) -> UnitSpeed {
            UnitSpeed(symbol: "", converter: UnitConverterLinear(coefficient: metersPerSecond))
        }

        private static func area(_ squareMeters: Double) -> UnitArea {
            UnitArea(symbol: "", converter: UnitConverterLinear(coefficient: squareMeters))
        }

        static let measures: [Measure] = [
            // Length
            Measure(unit: UnitLength.millimeters, kind: .length, listed: ["mm", "millimeter", "millimetern", "millimeters", "millimetre", "millimetres"]),
            Measure(unit: UnitLength.centimeters, kind: .length, listed: ["cm", "zentimeter", "zentimetern", "centimeter", "centimeters", "centimetre", "centimetres"]),
            Measure(unit: UnitLength.decimeters, kind: .length, listed: ["dm", "dezimeter", "dezimetern"]),
            Measure(unit: UnitLength.meters, kind: .length, listed: ["m", "meter", "metern", "meters", "metre", "metres"]),
            Measure(unit: UnitLength.kilometers, kind: .length, listed: ["km", "kilometer", "kilometern", "kilometers", "kilometre", "kilometres"]),
            Measure(unit: UnitLength.inches, kind: .length, listed: ["in", "inch", "inches", "zoll"]),
            Measure(unit: UnitLength.feet, kind: .length, listed: ["ft", "foot", "feet", "fuß", "fuss"]),
            Measure(unit: UnitLength.yards, kind: .length, listed: ["yd", "yard", "yards"]),
            Measure(unit: UnitLength.miles, kind: .length, listed: ["mi", "mile", "miles", "meile", "meilen"]),
            Measure(unit: UnitLength.nauticalMiles, kind: .length, listed: ["nmi", "seemeile", "seemeilen", "nautical mile", "nautical miles", "nautische meile", "nautische meilen"]),
            // Mass
            Measure(unit: UnitMass.milligrams, kind: .mass, listed: ["mg", "milligramm", "milligram", "milligrams"]),
            Measure(unit: UnitMass.grams, kind: .mass, listed: ["g", "gramm", "gram", "grams", "gramme", "grammes"]),
            Measure(unit: UnitMass.kilograms, kind: .mass, listed: ["kg", "kilo", "kilos", "kilogramm", "kilogram", "kilograms"]),
            Measure(unit: UnitMass.metricTons, kind: .mass, listed: ["t", "tonne", "tonnen", "tonnes", "metric ton", "metric tons"]),
            Measure(unit: UnitMass.ounces, kind: .mass, listed: ["oz", "ounce", "ounces", "unze", "unzen"], defined: mass(0.028349523125)),
            Measure(unit: UnitMass.pounds, kind: .mass, listed: ["lb", "lbs", "pound", "pounds", "pfund"], defined: mass(0.45359237)),
            Measure(unit: UnitMass.stones, kind: .mass, listed: ["st", "stone", "stones"], defined: mass(6.35029318)),
            // Temperature
            Measure(unit: UnitTemperature.celsius, kind: .temperature, listed: ["°c", "° c", "celsius", "grad celsius", "grad c", "degrees celsius", "degree celsius", "degrees c", "centigrade", "c", "grad", "degrees", "°", "摂氏", "섭씨", "摄氏度", "攝氏度", "摄氏", "攝氏"]),
            Measure(unit: UnitTemperature.fahrenheit, kind: .temperature, listed: ["°f", "° f", "fahrenheit", "grad fahrenheit", "grad f", "degrees fahrenheit", "degree fahrenheit", "degrees f", "f", "grad", "degrees", "°", "華氏", "화씨", "华氏度", "華氏度", "华氏"]),
            Measure(unit: UnitTemperature.kelvin, kind: .temperature, listed: ["k", "kelvin"]),
            // Volume
            Measure(unit: UnitVolume.milliliters, kind: .volume, listed: ["ml", "milliliter", "millilitern", "milliliters", "millilitre", "millilitres"]),
            Measure(unit: UnitVolume.centiliters, kind: .volume, listed: ["cl", "zentiliter"]),
            Measure(unit: UnitVolume.liters, kind: .volume, listed: ["l", "liter", "litern", "liters", "litre", "litres"]),
            Measure(unit: UnitVolume.cubicMeters, kind: .volume, listed: ["m³", "m3", "kubikmeter", "kubikmetern", "cubic meter", "cubic meters", "cubic metre", "cubic metres"]),
            Measure(unit: UnitVolume.gallons, kind: .volume, listed: ["gal", "gallon", "gallons", "gallone", "gallonen", "us gallon", "us gallons", "us-gallonen"], american: true, defined: volume(3.785411784)),
            Measure(unit: UnitVolume.imperialGallons, kind: .volume, listed: ["imperial gallon", "imperial gallons", "uk gallon", "uk gallons", "britische gallonen"]),
            Measure(unit: UnitVolume.quarts, kind: .volume, listed: ["qt", "quart", "quarts"], american: true, defined: volume(0.946352946)),
            Measure(unit: UnitVolume.pints, kind: .volume, listed: ["pint", "pints"], american: true, defined: volume(0.473176473)),
            Measure(unit: UnitVolume.cups, kind: .volume, listed: ["cup", "cups"], american: true),
            Measure(unit: UnitVolume.fluidOunces, kind: .volume, listed: ["fl oz", "fl. oz", "fluid ounce", "fluid ounces", "flüssigunze", "flüssigunzen", "oz"], american: true, defined: volume(0.0295735295625)),
            Measure(unit: UnitVolume.tablespoons, kind: .volume, listed: ["tbsp", "tablespoon", "tablespoons"], american: true, defined: volume(0.01478676478125)),
            Measure(unit: UnitVolume.teaspoons, kind: .volume, listed: ["tsp", "teaspoon", "teaspoons"], american: true, defined: volume(0.00492892159375)),
            // Speed
            Measure(unit: UnitSpeed.kilometersPerHour, kind: .speed, listed: ["km/h", "kmh", "kph", "stundenkilometer", "stundenkilometern", "kilometer pro stunde", "kilometers per hour", "kilometres per hour"], defined: speed(1 / 3.6)),
            Measure(unit: UnitSpeed.milesPerHour, kind: .speed, listed: ["mph", "miles per hour", "meilen pro stunde"]),
            Measure(unit: UnitSpeed.metersPerSecond, kind: .speed, listed: ["m/s", "meter pro sekunde", "meters per second", "metres per second"]),
            Measure(unit: UnitSpeed.knots, kind: .speed, listed: ["kn", "kt", "knot", "knots", "knoten"], defined: speed(1852.0 / 3600)),
            // Area
            Measure(unit: UnitArea.squareCentimeters, kind: .area, listed: ["cm²", "cm2", "quadratzentimeter", "quadratzentimetern", "square centimeter", "square centimeters", "square centimetre", "square centimetres"]),
            Measure(unit: UnitArea.squareMeters, kind: .area, listed: ["m²", "m2", "qm", "quadratmeter", "quadratmetern", "square meter", "square meters", "square metre", "square metres", "sq m"]),
            Measure(unit: UnitArea.squareKilometers, kind: .area, listed: ["km²", "km2", "qkm", "quadratkilometer", "quadratkilometern", "square kilometer", "square kilometers", "square kilometre", "square kilometres", "sq km"]),
            Measure(unit: UnitArea.hectares, kind: .area, listed: ["ha", "hektar", "hectare", "hectares"]),
            Measure(unit: UnitArea.acres, kind: .area, listed: ["ac", "acre", "acres"], defined: area(4046.8564224)),
            Measure(unit: UnitArea.squareFeet, kind: .area, listed: ["ft²", "ft2", "sq ft", "sqft", "square foot", "square feet", "quadratfuß", "quadratfuss"], defined: area(0.09290304)),
            Measure(unit: UnitArea.squareInches, kind: .area, listed: ["in²", "sq in", "square inch", "square inches", "quadratzoll"]),
            Measure(unit: UnitArea.squareYards, kind: .area, listed: ["yd²", "sq yd", "square yard", "square yards"], defined: area(0.83612736)),
            Measure(unit: UnitArea.squareMiles, kind: .area, listed: ["mi²", "sq mi", "square mile", "square miles", "quadratmeile", "quadratmeilen"], defined: area(2_589_988.110336)),
            // Data size. "mb" and "gb" are bytes however they are typed;
            // bits are written out ("mbit").
            Measure(unit: UnitInformationStorage.bits, kind: .data, listed: ["bit", "bits"]),
            Measure(unit: UnitInformationStorage.bytes, kind: .data, listed: ["byte", "bytes", "b"]),
            Measure(unit: UnitInformationStorage.kilobytes, kind: .data, listed: ["kb", "kilobyte", "kilobytes"]),
            Measure(unit: UnitInformationStorage.megabytes, kind: .data, listed: ["mb", "megabyte", "megabytes"]),
            Measure(unit: UnitInformationStorage.gigabytes, kind: .data, listed: ["gb", "gigabyte", "gigabytes"]),
            Measure(unit: UnitInformationStorage.terabytes, kind: .data, listed: ["tb", "terabyte", "terabytes"]),
            Measure(unit: UnitInformationStorage.petabytes, kind: .data, listed: ["pb", "petabyte", "petabytes"]),
            Measure(unit: UnitInformationStorage.kibibytes, kind: .data, listed: ["kib", "kibibyte", "kibibytes"]),
            Measure(unit: UnitInformationStorage.mebibytes, kind: .data, listed: ["mib", "mebibyte", "mebibytes"]),
            Measure(unit: UnitInformationStorage.gibibytes, kind: .data, listed: ["gib", "gibibyte", "gibibytes"]),
            Measure(unit: UnitInformationStorage.tebibytes, kind: .data, listed: ["tib", "tebibyte", "tebibytes"]),
            Measure(unit: UnitInformationStorage.kilobits, kind: .data, listed: ["kbit", "kilobit", "kilobits"]),
            Measure(unit: UnitInformationStorage.megabits, kind: .data, listed: ["mbit", "megabit", "megabits"]),
            Measure(unit: UnitInformationStorage.gigabits, kind: .data, listed: ["gbit", "gigabit", "gigabits"]),
            // Time
            Measure(unit: UnitDuration.milliseconds, kind: .time, listed: ["ms", "millisekunde", "millisekunden", "millisecond", "milliseconds"]),
            Measure(unit: UnitDuration.seconds, kind: .time, listed: ["s", "sek", "sec", "secs", "sekunde", "sekunden", "second", "seconds"]),
            Measure(unit: UnitDuration.minutes, kind: .time, listed: ["min", "mins", "minute", "minuten", "minutes", "m"]),
            Measure(unit: UnitDuration.hours, kind: .time, listed: ["h", "std", "stunde", "stunden", "hour", "hours", "hr", "hrs"]),
            Measure(unit: day, kind: .time, listed: [
                "d", "tag", "tage", "tagen", "day", "days", "jour", "jours", "día", "días", "dia", "dias", "giorno", "giorni",
                "день", "дня", "дней", "днях", "дні", "днів", "μέρα", "μέρες", "ημέρα", "ημέρες", "日", "日間", "天", "일",
            ], days: 1),
            Measure(unit: week, kind: .time, listed: [
                "woche", "wochen", "week", "weeks", "semaine", "semaines", "semana", "semanas", "settimana", "settimane",
                "неделя", "недели", "недель", "неделях", "тиждень", "тижні", "тижнів", "тижнях", "εβδομάδα", "εβδομάδες",
                "週間", "週", "周", "星期", "個星期", "个星期", "주",
            ], days: 7),
        ]

        /// Every name of every unit: the listed ones first, then what the
        /// system calls the unit in each app language, for one, two and
        /// five of it (Russian has a form for each), and the forms a
        /// Russian or Ukrainian sentence puts it in after "в".
        private static let names: (units: [String: [Int]], longest: Int) = {
            var units: [String: [Int]] = [:]
            var longest = 1
            func add(_ name: String, _ index: Int) {
                let name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". \u{00A0}\u{202F}")).lowercased()
                guard !name.isEmpty, !name.dropLast().contains(where: \.isNumber),
                      !(units[name] ?? []).contains(index) else { return }
                units[name, default: []].append(index)
                longest = max(longest, name.count)
            }
            for (index, measure) in measures.enumerated() {
                for name in measure.listed { add(name, index) }
            }
            for language in AppLanguage.allCases where language != .automatic {
                let slavic = language == .russian || language == .ukrainian
                for style in [Formatter.UnitStyle.long, .medium] {
                    let formatter = MeasurementFormatter()
                    formatter.locale = Locale(identifier: language.rawValue)
                    formatter.unitStyle = style
                    formatter.unitOptions = .providedUnit
                    for (index, measure) in measures.enumerated() where measure.days == nil {
                        let unit: Unit = measure.unit
                        var forms = [formatter.string(from: unit)]
                        for count in [1.0, 2.0, 5.0] {
                            let measurement: Measurement<Unit> = Measurement(value: count, unit: unit)
                            let text = formatter.string(from: measurement)
                            // "1 Kilometer", not "摂氏1度": only a name
                            // that follows its number can be found after one.
                            guard let first = text.first, first.isNumber else { continue }
                            forms.append(String(text.drop(while: { $0.isNumber || $0.isWhitespace })))
                        }
                        for form in forms {
                            add(form, index)
                            guard slavic, style == .long, let last = form.last, form.count > 3 else { continue }
                            // "в километрах", "в милях", "в километры".
                            let stem = "аяьиы".contains(last) ? String(form.dropLast()) : form
                            for ending in ["ах", "ях", "ы", "и"] { add(stem + ending, index) }
                        }
                    }
                }
            }
            return (units, longest)
        }()

        /// Builds the table of names (a few thousand calls into the
        /// system's formatters), so that the first question does not wait
        /// for it. See `Tools.prepare`.
        static func prepare() {
            _ = names.longest
        }

        // MARK: - Reading the question

        struct Found {
            let value: Double
            /// How many places the number was typed with.
            let digits: Int
            let from: Measure
            let to: Measure
            let range: Range<String.Index>
        }

        /// The unit names that start at `index`, longest first.
        private static func units(in text: String, at index: String.Index) -> [(indices: [Int], end: String.Index)] {
            var matches: [(indices: [Int], end: String.Index)] = []
            let limit = text.distance(from: index, to: text.endIndex)
            var length = min(names.longest, limit)
            while length >= 1 {
                defer { length -= 1 }
                let end = text.index(index, offsetBy: length)
                guard let indices = names.units[String(text[index..<end])] else { continue }
                // "m" is not the start of "mal": a name ends where its
                // word ends. Scripts without spaces have no such edge.
                if end < text.endIndex, let last = text[text.index(before: end)].unicodeScalars.first,
                   !(0x2E80...0x9FFF).contains(last.value), !(0xAC00...0xD7AF).contains(last.value) {
                    let next = text[end]
                    if next.isLetter || next.isNumber || next == "²" || next == "³" || next == "/" { continue }
                }
                matches.append((indices, end))
            }
            return matches
        }

        private static func skipSpaces(_ text: String, _ index: String.Index) -> String.Index {
            var index = index
            while index < text.endIndex, text[index] == " " { index = text.index(after: index) }
            return index
        }

        /// What stands between "5 Meilen" and "Kilometern".
        private static let forward = try? NSRegularExpression(
            pattern: #"^\s*(?:(?:in|to|into|as|nach|zu|auf|en|a|em|para|в|у|на|σε|sind|ist|are|is|equals?|entspricht|entsprechen|es|son|sono|è|são|é|это|це|είναι)\s+(?:wie ?viele?\s+|how many\s+|how much\s+)?(?:den\s+|die\s+|das\s+|the\s+)?|=\s*|→\s*|->\s*|(?:は|を|って|等于|等於|是|係|有|换算成|換算成|换成|換成|转换成|轉換成|轉做|은|는|을|를|이|가)\s*(?:何|多少|幾多|几|幾|몇)?\s*|(?:何|多少|幾多|几|幾|몇)\s*)"#)

        /// "Wie viele Kilometer sind", "how many feet are there in".
        private static let asking = try? NSRegularExpression(
            pattern: #"(?<![\p{L}])(?:wie ?viele?|how many|how much|combien de |combien d'|cu[aá]nt[oa]s|quant[ie]|quant[oa]s|сколько|скільки|πόσ(?:α|ες|οι|ους|η))\s*"#)

        private static let between: Set<String> = [
            "sind", "ist", "hat", "haben", "ergeben", "entsprechen", "in", "are", "is", "there", "make", "makes", "up",
            "equal", "equals", "has", "have", "does", "do", "to", "font", "fait", "dans", "y", "a-t-il", "il", "a", "son",
            "hay", "en", "tiene", "sono", "ci", "fanno", "ha", "são", "há", "em", "tem", "в", "у", "это", "це", "είναι",
            "έχει", "σε", "ein", "eine", "einem", "einer", "an", "one", "un", "une", "una", "um", "uma", "the", "of",
        ]

        private static let single: Set<String> = [
            "ein", "eine", "einem", "einer", "einen", "a", "an", "one", "un", "une", "una", "um", "uma", "один", "одна",
            "одном", "одной", "ένα", "μία",
        ]

        private static let numbers = Tools.compiled(#"(?<![\d.,'\p{L}])"# + Tools.numberPattern)
        private static let sign = Tools.compiled(#"(?<![\d)\p{L}])([-−]|minus)\s?$"#)

        static func conversion(in text: String, style: NumberStyle) -> Found? {
            /// The conversion of an amount that starts at `start` and
            /// whose unit starts at `unitStart`.
            func reading(value: Double, digits: Int, start: String.Index, unitStart: String.Index) -> Found? {
                for first in units(in: text, at: unitStart) {
                    // "5 Meilen in Kilometern", "5英里等于多少公里".
                    let rest = String(text[first.end...])
                    if let forward, let link = forward.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
                       let linked = Range(link.range, in: rest), !linked.isEmpty {
                        let after = text.index(first.end, offsetBy: rest.distance(from: rest.startIndex, to: linked.upperBound))
                        for second in units(in: text, at: after) {
                            if let pair = pair(first.indices, second.indices) {
                                return Found(value: value, digits: digits, from: pair.0, to: pair.1, range: start..<second.end)
                            }
                        }
                    }
                    // "Wie viele Kilometer sind 5 Meilen?"
                    if let asked = asked(in: text, before: start), let pair = pair(first.indices, asked.indices) {
                        return Found(value: value, digits: digits, from: pair.0, to: pair.1, range: asked.start..<first.end)
                    }
                }
                return nil
            }
            guard let numbers else { return nil }
            for match in numbers.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text),
                      let decimal = Tools.number(String(text[range]), style: style) else { continue }
                var start = range.lowerBound
                var value = NSDecimalNumber(decimal: decimal).doubleValue
                // "-40 °C", "minus 40 Grad".
                let head = String(text[..<start])
                if let match = sign?.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
                   let signed = Range(match.range, in: head) {
                    value = -value
                    start = text.index(text.startIndex, offsetBy: head.distance(from: head.startIndex, to: signed.lowerBound))
                }
                var copy = decimal
                let plain = NSDecimalString(&copy, Locale(identifier: "en_US_POSIX"))
                let digits = plain.firstIndex(of: ".").map { plain.distance(from: $0, to: plain.endIndex) - 1 } ?? 0
                if let found = reading(value: value, digits: digits, start: start, unitStart: skipSpaces(text, range.upperBound)) {
                    return found
                }
            }
            // "Wie viele Sekunden hat ein Tag?", "a mile in km".
            for word in text.split(separator: " ", omittingEmptySubsequences: true) where single.contains(String(word)) {
                if let found = reading(value: 1, digits: 0, start: word.startIndex, unitStart: skipSpaces(text, word.endIndex)) {
                    return found
                }
            }
            return nil
        }

        /// The unit a question asks for before it gives the amount: "wie
        /// viele kilometer sind" in front of `index`, and nothing else
        /// between them.
        private static func asked(in text: String, before index: String.Index) -> (indices: [Int], start: String.Index)? {
            guard let asking else { return nil }
            let head = String(text[..<index])
            for match in asking.matches(in: head, range: NSRange(head.startIndex..., in: head)).reversed() {
                guard let range = Range(match.range, in: head) else { continue }
                let unitStart = text.index(text.startIndex, offsetBy: head.distance(from: head.startIndex, to: range.upperBound))
                for unit in units(in: text, at: unitStart) where unit.end <= index {
                    let gap = text[unit.end..<index].split(whereSeparator: { $0 == " " || $0 == "," })
                    if gap.allSatisfy({ between.contains(String($0)) }) {
                        let start = text.index(text.startIndex, offsetBy: head.distance(from: head.startIndex, to: range.lowerBound))
                        return (unit.indices, start)
                    }
                }
            }
            return nil
        }

        /// The first reading of two names that can be converted: the same
        /// kind of measure, and not the same unit.
        private static func pair(_ first: [Int], _ second: [Int]) -> (Measure, Measure)? {
            for one in first {
                for two in second where one != two && measures[one].kind == measures[two].kind {
                    return (measures[one], measures[two])
                }
            }
            return nil
        }

        // MARK: - Converting and writing

        static func convert(_ value: Double, from: Dimension, to: Dimension) -> Double? {
            func through<Unit: Dimension>(_ type: Unit.Type) -> Double? {
                guard let source = from as? Unit, let target = to as? Unit else { return nil }
                return Measurement(value: value, unit: source).converted(to: target).value
            }
            return through(UnitLength.self) ?? through(UnitMass.self) ?? through(UnitTemperature.self)
                ?? through(UnitVolume.self) ?? through(UnitSpeed.self) ?? through(UnitArea.self)
                ?? through(UnitInformationStorage.self) ?? through(UnitDuration.self)
        }

        /// Six significant digits, or four places for a large number:
        /// 8,04672 km, 37,7778 °C, 12.345,678 km. Whether that cut
        /// anything off decides between "=" and "≈".
        static func rounded(_ value: Double) -> (value: Double, digits: Int, rounded: Bool) {
            guard value != 0 else { return (0, 0, false) }
            let size = Int(floor(log10(abs(value)))) + 1
            let places = min(15, size >= 2 ? 4 : 6 - size)
            let factor = pow(10.0, Double(places))
            let result = (value * factor).rounded() / factor
            // Trailing zeros are not places: "8,0467" stays, "62,1000" is 62,1.
            var digits = places
            var scaled = (result * factor).rounded()
            while digits > 0, scaled.truncatingRemainder(dividingBy: 10) == 0 {
                scaled /= 10
                digits -= 1
            }
            // Floating point is good for fifteen digits; a difference
            // beyond the twelfth is its noise, not a rounding.
            return (result, digits, abs(result - value) > abs(value) * 1e-12)
        }

        private static func plain(_ value: Double, digits: Int) -> String {
            String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)
        }

        /// "5 Meilen", "8,04672 Kilometer", "2 gallons (US)".
        private static func written(_ value: Double, _ measure: Measure, digits: Int, language: AppLanguage) -> String {
            let locale = language.locale ?? Locale(identifier: "en")
            var text: String
            if let days = measure.days {
                // Days and weeks: `UnitDuration` stops at hours, so the
                // name comes from the duration style.
                text = Duration.seconds(value * days * 86_400).formatted(
                    .units(allowed: [days == 7 ? .weeks : .days], width: .wide,
                           fractionalPart: digits == 0 ? .hide : .show(length: digits))
                    .locale(locale))
            } else {
                let formatter = MeasurementFormatter()
                formatter.locale = locale
                formatter.unitStyle = .long
                formatter.unitOptions = .providedUnit
                formatter.numberFormatter.maximumFractionDigits = digits
                formatter.numberFormatter.minimumFractionDigits = 0
                let measurement: Measurement<Unit> = Measurement(value: value, unit: measure.unit)
                text = formatter.string(from: measurement)
            }
            if measure.american, !text.contains("US"), !text.contains("амер") { text += " (US)" }
            return text
        }
    }
}
