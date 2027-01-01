import Foundation

enum PortionPreset: Double, CaseIterable, Identifiable {
    case half = 0.5
    case threeQuarters = 0.75
    case standard = 1.0
    case oneAndHalf = 1.5
    case double = 2.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .half: "0.5×"
        case .threeQuarters: "0.75×"
        case .standard: "1×"
        case .oneAndHalf: "1.5×"
        case .double: "2×"
        }
    }

    var accessibilityLabel: String {
        "\(label) portion"
    }
}

/// Lossless portion scaling for calories, macros, and quantity strings.
/// Always emits POSIX-formatted numbers (decimal `.` and no thousands grouping)
/// so `UnitSystem.convertQuantity` continues to parse and convert scaled values on all locales.
enum PortionScaler {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    static func scaleCalories(_ base: Double, by multiplier: Double) -> Double {
        max(0, (base * multiplier).rounded())
    }

    static func scaleMacro(_ base: Double?, by multiplier: Double) -> Double? {
        base.map { max(0, ($0 * multiplier * 10).rounded() / 10) }
    }

    /// Formats a scaled numeric value in POSIX locale without thousands separators.
    /// Uses up to 2 decimals for values `< 1` (e.g., `0.25`) and up to 1 decimal for `>= 1`,
    /// stripping trailing zeros.
    static func formatNumber(_ value: Double) -> String {
        let clamped = max(0, value)
        if clamped < 1.0 {
            let rounded = (clamped * 100).rounded() / 100
            if rounded >= 1.0 {
                return "1"
            }
            let raw = String(format: "%.2f", locale: posixLocale, rounded)
            return trimTrailingZeros(raw)
        } else {
            let rounded = (clamped * 10).rounded() / 10
            if rounded == rounded.rounded() {
                return String(format: "%.0f", locale: posixLocale, rounded)
            }
            let raw = String(format: "%.1f", locale: posixLocale, rounded)
            return trimTrailingZeros(raw)
        }
    }

    static func formatMultiplier(_ multiplier: Double) -> String {
        "\(formatNumber(multiplier))×"
    }

    /// Scales a leading numeric quantity while keeping the bare trailing unit token intact
    /// (e.g. `"200 g"` * `0.5` -> `"100 g"`, `"1/2 cup"` * `0.5` -> `"0.25 cup"`,
    /// `"100-150 g"` * `0.5` -> `"50-75 g"`).
    /// Appends `" (0.5×)"` only when no leading numeric value exists (e.g. `"a handful"`).
    static func scaleQuantity(_ raw: String, by multiplier: Double) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, multiplier > 0 else { return raw }
        if abs(multiplier - 1.0) < 0.0001 { return raw }

        let scanner = Scanner(string: trimmed)
        scanner.charactersToBeSkipped = nil
        scanner.locale = posixLocale

        guard let firstNum = scanner.scanDouble() else {
            return "\(trimmed) (\(formatMultiplier(multiplier)))"
        }

        let afterFirstIndex = scanner.currentIndex

        // 1. Simple fraction: e.g. "1/2 cup", "3/4 oz"
        if scanner.scanString("/") != nil, let denominator = scanner.scanDouble(), denominator > 0 {
            let scaled = (firstNum / denominator) * multiplier
            let rest = String(trimmed[scanner.currentIndex...])
            return formatNumber(scaled) + adjustServingPlural(rest, for: scaled)
        }

        // Reset to afterFirstIndex for subsequent checks
        scanner.currentIndex = afterFirstIndex

        // 2. Mixed fraction: e.g. "1 1/2 cups"
        if let spaces = scanner.scanCharacters(from: .whitespaces), !spaces.isEmpty {
            let beforeNumerator = scanner.currentIndex
            if let num = scanner.scanDouble(),
               scanner.scanString("/") != nil,
               let den = scanner.scanDouble(),
               den > 0 {
                let scaled = (firstNum + num / den) * multiplier
                let rest = String(trimmed[scanner.currentIndex...])
                return formatNumber(scaled) + adjustServingPlural(rest, for: scaled)
            }
            scanner.currentIndex = beforeNumerator
        }

        // Reset to afterFirstIndex for range check
        scanner.currentIndex = afterFirstIndex

        // 3. Range: e.g. "100-150 g", "1–2 cups", "100 - 150 g"
        let preSepSpaces = scanner.scanCharacters(from: .whitespaces) ?? ""
        if let dash = scanner.scanString("-") ?? scanner.scanString("–") {
            let postSepSpaces = scanner.scanCharacters(from: .whitespaces) ?? ""
            if let secondNum = scanner.scanDouble(), secondNum >= firstNum {
                let scaledFirst = firstNum * multiplier
                let scaledSecond = secondNum * multiplier
                let rest = String(trimmed[scanner.currentIndex...])
                return "\(formatNumber(scaledFirst))\(preSepSpaces)\(dash)\(postSepSpaces)\(formatNumber(scaledSecond))\(rest)"
            }
        }

        // 4. Standard leading number + unit token: e.g. "200 g", "200ml", "1 cup"
        let rest = String(trimmed[afterFirstIndex...])
        let scaled = firstNum * multiplier
        return formatNumber(scaled) + adjustServingPlural(rest, for: scaled)
    }

    /// Reverses scaling on a quantity string edited while `fromMultiplier` was active.
    static func normalizeQuantity(_ raw: String, fromMultiplier multiplier: Double) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, multiplier > 0, abs(multiplier - 1.0) >= 0.0001 else { return raw }

        let suffix = " (\(formatMultiplier(multiplier)))"
        if trimmed.hasSuffix(suffix) {
            return String(trimmed.dropLast(suffix.count))
        }

        let scanner = Scanner(string: trimmed)
        scanner.charactersToBeSkipped = nil
        scanner.locale = posixLocale
        guard scanner.scanDouble() != nil else {
            return raw
        }

        return scaleQuantity(trimmed, by: 1.0 / multiplier)
    }

    // MARK: - Helpers

    private static func trimTrailingZeros(_ numberString: String) -> String {
        guard numberString.contains(".") else { return numberString }
        var result = numberString
        while result.last == "0" {
            result.removeLast()
        }
        if result.last == "." {
            result.removeLast()
        }
        return result.isEmpty ? "0" : result
    }

    private static func adjustServingPlural(_ rest: String, for value: Double) -> String {
        let isSingular = abs(value - 1.0) < 0.005
        if rest == " serving" && !isSingular {
            return " servings"
        } else if rest == " servings" && isSingular {
            return " serving"
        }
        return rest
    }
}
