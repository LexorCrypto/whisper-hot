import Foundation

/// A single find-and-replace rule applied to transcripts after STT.
/// Case-insensitive matching, preserves surrounding whitespace.
struct WordReplacement: Codable, Identifiable, Equatable {
    var id: UUID
    var from: String
    var to: String

    init(id: UUID = UUID(), from: String, to: String) {
        self.id = id
        self.from = from
        self.to = to
    }

    /// Match literal whole words or phrases, case-insensitively.
    func apply(to text: String) -> String {
        replacing(in: text, reserving: [])
    }

    private func matches(in text: String) -> [Range<String.Index>] {
        guard !from.isEmpty else { return [] }
        var matches: [Range<String.Index>] = []
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = text.range(of: from, options: .caseInsensitive, range: cursor..<text.endIndex),
              !range.isEmpty {
            if Self.isBoundary(range.lowerBound, in: text), Self.isBoundary(range.upperBound, in: text) {
                matches.append(range)
            }
            // An overlapping occurrence may still be usable when a longer
            // rule reserves the first occurrence (e.g. "one x x x").
            cursor = text.index(after: range.lowerBound)
        }
        return matches
    }

    private static func isBoundary(_ position: String.Index, in text: String) -> Bool {
        guard position != text.startIndex, position != text.endIndex else { return true }
        let previous = text.index(before: position)
        let left = text[previous]
        let right = text[position]
        if left.isDictionaryWordCharacter, right.isDictionaryWordCharacter { return false }
        if left.isDictionaryHyphen, right.isDictionaryWordCharacter, previous != text.startIndex {
            return !text[text.index(before: previous)].isDictionaryWordCharacter
        }
        if left.isDictionaryWordCharacter, right.isDictionaryHyphen {
            let next = text.index(after: position)
            return next == text.endIndex || !text[next].isDictionaryWordCharacter
        }
        return true
    }

    private func replacing(in text: String, reserving longerRules: ArraySlice<WordReplacement>) -> String {
        let ranges = matches(in: text)
        guard !ranges.isEmpty else { return text }
        // Reserve the longest overlapping phrases first; equal lengths keep
        // user order. Other rules can still consume an earlier replacement.
        let length = from.count
        let longer = longerRules.filter { $0.from.count > length }
            .sorted { $0.from.count > $1.from.count }
        let reserved = NSMutableIndexSet()
        for rule in longer {
            for match in rule.matches(in: text) {
                let span = NSRange(match, in: text)
                if !reserved.intersects(in: span) { reserved.add(in: span) }
            }
        }
        var result = ""
        var start = text.startIndex
        for range in ranges where range.lowerBound >= start && !reserved.intersects(in: NSRange(range, in: text)) {
            result += text[start..<range.lowerBound]
            result += to
            start = range.upperBound
        }
        result += text[start...]
        return result
    }

    /// Built-in defaults for common tech terms that STT often misrecognizes.
    static let defaults: [WordReplacement] = [
        WordReplacement(from: "коммит", to: "commit"),
        WordReplacement(from: "деплой", to: "deploy"),
        WordReplacement(from: "пуш", to: "push"),
        WordReplacement(from: "пул", to: "pull"),
        WordReplacement(from: "пул реквест", to: "pull request"),
        WordReplacement(from: "пул-реквест", to: "pull request"),
        WordReplacement(from: "мёрж", to: "merge"),
        WordReplacement(from: "мерж", to: "merge"),
        WordReplacement(from: "кодекс", to: "Codex"),
        WordReplacement(from: "опенклоу", to: "OpenClaw"),
        WordReplacement(from: "клауд", to: "Claude"),
        WordReplacement(from: "гитхаб", to: "GitHub"),
        WordReplacement(from: "докер", to: "Docker"),
        WordReplacement(from: "кубернетес", to: "Kubernetes"),
        WordReplacement(from: "эндпоинт", to: "endpoint"),
        WordReplacement(from: "бэкенд", to: "backend"),
        WordReplacement(from: "фронтенд", to: "frontend"),
        WordReplacement(from: "фреймворк", to: "framework"),
    ]

    /// Apply all replacements in order.
    static func applyAll(_ replacements: [WordReplacement], to text: String) -> String {
        var result = text
        for (index, rule) in replacements.enumerated() {
            result = rule.replacing(in: result, reserving: replacements[(index + 1)...])
        }
        return result
    }
}

private extension Character {
    var isDictionaryWordCharacter: Bool {
        if isLetter || isNumber { return true }
        switch unicodeScalars.first?.properties.generalCategory {
        case .connectorPunctuation, .spacingMark, .nonspacingMark, .enclosingMark: return true
        default: return false
        }
    }

    var isDictionaryHyphen: Bool {
        self == "-" || self == "\u{2010}" || self == "\u{2011}"
    }
}
