//
//  ToolsCalculatorMath.swift
//  AIGoodbye
//
//  The arithmetic behind `Tools.Calculator`: fractions of whole numbers
//  held in `Decimal`, so that a third times three is one and not
//  0.999..., and every step knows whether it is still exact. Where exact
//  is not possible (a root that does not come out, a quotient that never
//  ends, a number past Decimal's 38 digits) the value is marked rounded
//  and the answer says "≈" instead of "=".
//

import Foundation

nonisolated extension Tools.Calculator {

    enum Failure: Error, Equatable {
        case divisionByZero
        /// The square root of a negative number.
        case noRealRoot
        /// Past what the app computes ("9^9^9").
        case outOfRange
        /// Zero to the power of zero, the factorial of a fraction.
        case undefined
    }

    /// A number as a fraction in lowest terms. Once `exact` is false the
    /// denominator is 1 and the numerator a rounded decimal.
    struct Value: Equatable {
        var numerator: Decimal
        var denominator: Decimal = 1
        var exact = true
        /// Written with a percent sign: "80 + 15 %" adds fifteen percent
        /// of the eighty, as the percent key of a calculator does.
        var isPercent = false

        init(_ whole: Int) {
            numerator = Decimal(whole)
        }

        init(rounded: Decimal) {
            numerator = rounded
            exact = false
        }

        /// A decimal as typed: 3.5 is 7/2.
        init(_ decimal: Decimal) {
            var compact = decimal
            NSDecimalCompact(&compact)
            if compact.exponent >= 0 {
                numerator = compact
            } else {
                let scale = Decimal(sign: .plus, exponent: -compact.exponent, significand: 1)
                numerator = Decimal(sign: compact.sign, exponent: 0, significand: compact.significand)
                denominator = scale
                self = Exact.reduced(self)
            }
        }

        fileprivate init(numerator: Decimal, denominator: Decimal) {
            self.numerator = numerator
            self.denominator = denominator
        }

        /// The value without its percent sign.
        var plain: Value {
            var copy = self
            copy.isPercent = false
            return copy
        }

        var isWhole: Bool { exact && denominator == 1 }

        /// The value as a decimal, and whether that decimal is the value
        /// itself or the nearest 38 digits to it.
        var decimal: (number: Decimal, exact: Bool) {
            guard exact else { return (numerator, false) }
            if denominator == 1 { return (numerator, true) }
            guard let quotient = Whole.quotient(numerator, denominator) else { return (numerator, false) }
            return (quotient, Whole.product(quotient, denominator) == numerator)
        }
    }

    // MARK: - Whole numbers in Decimal

    /// Decimal as a 38-digit integer: every result is either exact or nil.
    enum Whole {
        static let posix = Locale(identifier: "en_US_POSIX")

        /// How many digits the number has without its trailing zeros.
        static func digits(_ value: Decimal) -> Int {
            guard value != 0 else { return 0 }
            var compact = value.magnitude
            NSDecimalCompact(&compact)
            var significand = Decimal(sign: .plus, exponent: 0, significand: compact.significand)
            return NSDecimalString(&significand, posix).count
        }

        /// How many digits it takes to write it out.
        static func length(_ value: Decimal) -> Int {
            var copy = value.magnitude
            return NSDecimalString(&copy, posix).count
        }

        static func product(_ left: Decimal, _ right: Decimal) -> Decimal? {
            if left == 0 || right == 0 { return 0 }
            guard digits(left) + digits(right) <= 38 else { return nil }
            var a = left, b = right, result = Decimal()
            guard NSDecimalMultiply(&result, &a, &b, .plain) == .noError, !result.isNaN else { return nil }
            return result
        }

        static func sum(_ left: Decimal, _ right: Decimal) -> Decimal? {
            guard length(left) <= 37, length(right) <= 37 else { return nil }
            var a = left, b = right, result = Decimal()
            guard NSDecimalAdd(&result, &a, &b, .plain) == .noError, !result.isNaN else { return nil }
            return result
        }

        static func quotient(_ left: Decimal, _ right: Decimal) -> Decimal? {
            guard right != 0 else { return nil }
            var a = left, b = right, result = Decimal()
            let error = NSDecimalDivide(&result, &a, &b, .plain)
            guard error == .noError || error == .lossOfPrecision, !result.isNaN else { return nil }
            return result
        }

        static func rounded(_ value: Decimal, scale: Int, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
            var copy = value, result = Decimal()
            NSDecimalRound(&result, &copy, scale, mode)
            return result
        }

        static func isWhole(_ value: Decimal) -> Bool {
            rounded(value, scale: 0) == value
        }

        /// The remainder of two whole numbers, `left` not negative and
        /// `right` positive.
        static func remainder(_ left: Decimal, _ right: Decimal) -> Decimal? {
            guard let ratio = quotient(left, right) else { return nil }
            let floor = rounded(ratio, scale: 0, mode: .down)
            guard let back = product(floor, right) else { return nil }
            var rest = left - back
            // The quotient is rounded to 38 digits, so its whole part can
            // be one off at the very edge.
            var guardCount = 0
            while rest < 0, guardCount < 3 { rest += right; guardCount += 1 }
            while rest >= right, guardCount < 6 { rest -= right; guardCount += 1 }
            return rest >= 0 && rest < right ? rest : nil
        }

        static func greatestCommonDivisor(_ left: Decimal, _ right: Decimal) -> Decimal {
            var a = left.magnitude, b = right.magnitude
            var steps = 0
            while b != 0 {
                guard let rest = remainder(a, b), steps < 400 else { return 1 }
                (a, b) = (b, rest)
                steps += 1
            }
            return a == 0 ? 1 : a
        }

        /// The whole square root of a whole number, when it has one.
        static func root(_ value: Decimal) -> Decimal? {
            if value == 0 { return 0 }
            guard value > 0 else { return nil }
            var guess = Decimal(NSDecimalNumber(decimal: value).doubleValue.squareRoot())
            for _ in 0..<8 {
                guard guess != 0, let ratio = quotient(value, guess) else { return nil }
                guess = (guess + ratio) / 2
            }
            let candidate = rounded(guess, scale: 0)
            return product(candidate, candidate) == value ? candidate : nil
        }
    }

    // MARK: - Arithmetic

    enum Exact {

        static func reduced(_ value: Value) -> Value {
            guard value.exact else { return value }
            var result = value
            if result.denominator < 0 {
                result.numerator = -result.numerator
                result.denominator = -result.denominator
            }
            if result.numerator == 0 {
                result.denominator = 1
                return result
            }
            let divisor = Whole.greatestCommonDivisor(result.numerator, result.denominator)
            if divisor != 1, let top = Whole.quotient(result.numerator, divisor),
               let bottom = Whole.quotient(result.denominator, divisor),
               Whole.isWhole(top), Whole.isWhole(bottom) {
                result.numerator = top
                result.denominator = bottom
            }
            return result
        }

        /// The value rounded, for the steps that cannot stay exact.
        private static func rounded(_ value: Value) -> Decimal {
            value.decimal.number
        }

        private static func checked(_ number: Decimal) throws -> Value {
            guard !number.isNaN else { throw Failure.outOfRange }
            return Value(rounded: number)
        }

        static func add(_ left: Value, _ right: Value) throws -> Value {
            if left.exact, right.exact,
               let a = Whole.product(left.numerator, right.denominator),
               let b = Whole.product(right.numerator, left.denominator),
               let top = Whole.sum(a, b),
               let bottom = Whole.product(left.denominator, right.denominator) {
                return reduced(Value(numerator: top, denominator: bottom))
            }
            return try checked(rounded(left) + rounded(right))
        }

        static func subtract(_ left: Value, _ right: Value) throws -> Value {
            var negative = right
            negative.numerator = -negative.numerator
            return try add(left, negative)
        }

        static func multiply(_ left: Value, _ right: Value) throws -> Value {
            if left.exact, right.exact,
               let top = Whole.product(left.numerator, right.numerator),
               let bottom = Whole.product(left.denominator, right.denominator) {
                return reduced(Value(numerator: top, denominator: bottom))
            }
            return try checked(rounded(left) * rounded(right))
        }

        static func divide(_ left: Value, _ right: Value) throws -> Value {
            guard right.numerator != 0 else { throw Failure.divisionByZero }
            if left.exact, right.exact,
               let top = Whole.product(left.numerator, right.denominator),
               let bottom = Whole.product(left.denominator, right.numerator) {
                return reduced(Value(numerator: top, denominator: bottom))
            }
            return try checked(rounded(left) / rounded(right))
        }

        static func power(_ base: Value, _ exponent: Value) throws -> Value {
            guard exponent.isWhole else {
                // "2^0,5": a root when the exponent is a half, otherwise
                // floating point, marked rounded.
                if exponent.exact, exponent.denominator == 2 {
                    var whole = exponent
                    whole.denominator = 1
                    return try root(power(base, whole))
                }
                let (number, _) = base.decimal
                guard number >= 0 else { throw Failure.noRealRoot }
                let result = Foundation.pow(NSDecimalNumber(decimal: number).doubleValue,
                                            NSDecimalNumber(decimal: exponent.decimal.number).doubleValue)
                guard result.isFinite else { throw Failure.outOfRange }
                return Value(rounded: Decimal(result))
            }
            let count = exponent.numerator
            if base.numerator == 0 {
                if count == 0 { throw Failure.undefined }
                if count < 0 { throw Failure.divisionByZero }
                return Value(0)
            }
            guard count.magnitude <= 4000 else { throw Failure.outOfRange }
            var remaining = NSDecimalNumber(decimal: count.magnitude).intValue
            var result = Value(1)
            var factor = base
            while remaining > 0 {
                if remaining & 1 == 1 { result = try multiply(result, factor) }
                remaining >>= 1
                if remaining > 0 { factor = try multiply(factor, factor) }
            }
            return count < 0 ? try divide(Value(1), result) : result
        }

        static func root(_ value: Value) throws -> Value {
            guard value.numerator >= 0 else { throw Failure.noRealRoot }
            if value.exact, let top = Whole.root(value.numerator), let bottom = Whole.root(value.denominator) {
                return reduced(Value(numerator: top, denominator: bottom))
            }
            let (number, _) = value.decimal
            guard number > 0 else { return Value(0) }
            var guess = Decimal(NSDecimalNumber(decimal: number).doubleValue.squareRoot())
            for _ in 0..<8 where guess != 0 {
                guess = (guess + number / guess) / 2
            }
            return try checked(guess)
        }

        static func factorial(_ value: Value) throws -> Value {
            guard value.isWhole, value.numerator >= 0 else { throw Failure.undefined }
            guard value.numerator <= 100 else { throw Failure.outOfRange }
            var result = Value(1)
            let count = NSDecimalNumber(decimal: value.numerator).intValue
            if count >= 2 {
                for factor in 2...count { result = try multiply(result, Value(factor)) }
            }
            return result
        }

        static func modulo(_ left: Value, _ right: Value) throws -> Value {
            guard left.isWhole, right.isWhole else { throw Failure.undefined }
            guard right.numerator != 0 else { throw Failure.divisionByZero }
            guard left.numerator >= 0, right.numerator > 0,
                  let rest = Whole.remainder(left.numerator, right.numerator) else { throw Failure.undefined }
            return Value(numerator: rest, denominator: 1)
        }
    }
}

// MARK: - The tree

nonisolated extension Tools.Calculator.Node {

    typealias Calculator = Tools.Calculator

    func value() throws -> Calculator.Value {
        typealias Exact = Calculator.Exact
        switch self {
        case .number(let number):
            return Calculator.Value(number)
        case .pi:
            return Calculator.Value(rounded: Decimal.pi)
        case .group(let inner):
            return try inner.value()
        case .negate(let inner):
            var value = try inner.value()
            value.numerator = -value.numerator
            return value
        case .percent(let inner):
            var value = try Exact.divide(inner.value().plain, Calculator.Value(100))
            value.isPercent = true
            return value
        case .root(let inner):
            return try Exact.root(inner.value().plain)
        case .factorial(let inner):
            return try Exact.factorial(inner.value().plain)
        case .binary(let operation, let leftNode, let rightNode):
            let left = try leftNode.value(), right = try rightNode.value()
            switch operation {
            case .add, .subtract:
                if right.isPercent, !left.isPercent {
                    let share = try Exact.multiply(left, right.plain)
                    return operation == .add ? try Exact.add(left, share) : try Exact.subtract(left, share)
                }
                var result = operation == .add ? try Exact.add(left.plain, right.plain)
                                               : try Exact.subtract(left.plain, right.plain)
                result.isPercent = left.isPercent && right.isPercent
                return result
            case .multiply, .percentOf:
                return try Exact.multiply(left.plain, right.plain)
            case .divide:
                return try Exact.divide(left.plain, right.plain)
            case .power:
                return try Exact.power(left.plain, right.plain)
            case .modulo:
                return try Exact.modulo(left.plain, right.plain)
            }
        }
    }

    /// The sum as the app read it, for the user to check: "(3,5 + 2) × 4",
    /// "√144", "15 % von 80".
    func written(language: AppLanguage, phrases: Tools.Phrases) -> String {
        func text(_ node: Tools.Calculator.Node) -> String { node.written(language: language, phrases: phrases) }
        switch self {
        case .number(let number):
            return Tools.formatted(number, language: language)
        case .pi:
            return "π"
        case .group(let inner):
            return "(" + text(inner) + ")"
        case .negate(let inner):
            return "\u{2212}" + text(inner)
        case .percent(let inner):
            return phrases.percent(text(inner))
        case .root(let inner):
            switch inner {
            case .number, .pi, .group: return "√" + text(inner)
            default: return "√(" + text(inner) + ")"
            }
        case .factorial(let inner):
            return text(inner) + "!"
        case .binary(let operation, let left, let right):
            switch operation {
            case .add: return text(left) + " + " + text(right)
            case .subtract: return text(left) + " \u{2212} " + text(right)
            case .multiply: return text(left) + " × " + text(right)
            case .divide: return text(left) + " ÷ " + text(right)
            case .modulo: return text(left) + " mod " + text(right)
            case .power: return text(left) + "^" + text(right)
            case .percentOf:
                return phrases.percentOf.replacingOccurrences(of: "{percent}", with: text(left))
                    .replacingOccurrences(of: "{base}", with: text(right))
            }
        }
    }
}

// MARK: - The result as written

nonisolated extension Tools.Calculator {

    /// A result as the answer shows it: every digit when it is exact and
    /// short, otherwise ten places, and whether that rounded it.
    struct Shown {
        let text: String
        let rounded: Bool

        init(_ value: Value, language: AppLanguage, phrases: Tools.Phrases) {
            var (number, exact) = value.decimal
            if value.isPercent { number *= 100 }
            let shown = Self.digits(number, exact: exact, language: language)
            text = value.isPercent ? phrases.percent(shown.text) : shown.text
            rounded = shown.rounded
        }

        private static func digits(_ number: Decimal, exact: Bool, language: AppLanguage) -> (text: String, rounded: Bool) {
            guard number != 0 else { return ("0", !exact) }
            var magnitude = number.magnitude
            let plain = NSDecimalString(&magnitude, Whole.posix)
            let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
            let whole = String(parts.first ?? "0")
            let fraction = parts.count > 1 ? String(parts[1]) : ""
            // A number past Decimal's digits that could not be kept exact:
            // its first ten digits and the power of ten.
            if !exact, whole.count > 15 {
                let power = whole.count - 1
                let mantissa = Whole.rounded(number * Decimal(sign: .plus, exponent: -power, significand: 1), scale: 9)
                return (Tools.formatted(mantissa, language: language) + " × 10^" + String(power), true)
            }
            if exact, fraction.count <= 16 {
                return (Tools.formatted(number, language: language), false)
            }
            // Ten places; for a small number, ten after its leading zeros.
            let zeros = whole == "0" ? fraction.prefix(while: { $0 == "0" }).count : 0
            let result = Whole.rounded(number, scale: zeros + 10)
            return (Tools.formatted(result, language: language), !exact || result != number)
        }
    }
}
