import Foundation

public enum MenuText {
    private static let trimmed = CharacterSet(charactersIn: " ,.;:·")

    /// The text as one menu line of at most `limit` characters: every run of white space, line breaks included, becomes
    /// one space; then the text is cut after the last whole word that fits, then "…".
    public static func oneLine(_ text: String, limit: Int = 48) -> String {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard text.count > limit else { return text }
        let head = text.prefix(max(limit - 1, 0))
        let next = text[text.index(text.startIndex, offsetBy: head.count)]
        var kept = Substring(head)
        if next != " ", let space = head.lastIndex(of: " ") {
            kept = head[..<space]
        }
        while let last = kept.last, last.unicodeScalars.allSatisfy(trimmed.contains) {
            kept = kept.dropLast()
        }
        return kept + "…"
    }
}
