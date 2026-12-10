import Foundation

public enum MenuText {
    private static let trimmed = CharacterSet(charactersIn: " ,.;:·")

    /// The text as one menu line of at most `limit` characters. Text with line breaks becomes its non-empty lines,
    /// trimmed and joined by single spaces; then the text is cut after the last whole word that fits, then "…".
    public static func oneLine(_ text: String, limit: Int = 48) -> String {
        let text = text.contains(where: \.isNewline) ? joinedLines(text) : text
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

    private static func joinedLines(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
