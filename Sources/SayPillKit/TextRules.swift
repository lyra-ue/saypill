import Foundation

public struct Correction: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var heard: String
    public var write: String
    public init(heard: String, write: String) { self.heard = heard; self.write = write }
}

public enum TextRules {
    /// Whole words only, any capitalisation. Longer entries win over shorter ones.
    public static func apply(_ corrections: [Correction], to text: String) -> String {
        corrections.filter { !$0.heard.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.heard.count > $1.heard.count }
            .reduce(text) { text, c in
                let words = c.heard.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
                let pattern = "(?<![\\p{L}\\p{N}])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])"
                return text.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: c.write),
                                                 options: [.regularExpression, .caseInsensitive])
            }
    }

    /// For models that write down every "uh". Plain "um" stays unless a comma follows, because it is a real German word.
    public static func removeFillers(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: ",?\\s*(?<!\\p{L})(?:uhm|uh|ähm|äh|hmm|um(?=,))(?!\\p{L}),?", options: .caseInsensitive)
        var out = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let range = Range(match.range, in: text)!
            var rest = String(out[range.upperBound...])
            let before = text[..<range.lowerBound].last { !$0.isWhitespace }
            if before == nil || ".!?".contains(before!), let i = rest.firstIndex(where: { !$0.isWhitespace }) {
                rest.replaceSubrange(i...i, with: rest[i].uppercased())
            }
            out = String(out[..<range.lowerBound]) + rest
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func join(_ a: String, _ b: String) -> String {
        let a = a.trimmingCharacters(in: .whitespacesAndNewlines), b = b.trimmingCharacters(in: .whitespacesAndNewlines)
        return a + (needsSpace(after: a.last, before: b.first) ? " " : "") + b
    }

    /// Keeps two dictations in a row from sticking together. Chinese and Japanese are written without spaces.
    static func needsSpace(after last: Character?, before next: Character?) -> Bool {
        guard let last, let next, !last.isWhitespace else { return false }
        return !"([{\"'“„‘‚/@#".contains(last) && !isUnspaced(last) && !isUnspaced(next)
    }
    private static func isUnspaced(_ c: Character) -> Bool {
        c.unicodeScalars.contains { (0x3000...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xFF00...0xFF65).contains($0.value) }
    }
}
