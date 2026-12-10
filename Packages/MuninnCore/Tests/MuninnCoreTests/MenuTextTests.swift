import Testing
@testable import MuninnCore

struct MenuTextTests {
    @Test func aShortTextComesBackUnchanged() {
        let text = "Recording stopped unexpectedly"
        #expect(text.count == 30)
        #expect(MenuText.oneLine(text) == text)
        #expect(MenuText.oneLine(String(repeating: "a", count: 48)) == String(repeating: "a", count: 48))
    }

    @Test func aLongSentenceIsCutAfterTheLastWholeWordThatFits() {
        let text = "The call audio stopped, so only your microphone was saved for this meeting"
        let line = MenuText.oneLine(text)
        #expect(line.count <= 48)
        #expect(line.hasSuffix("…"))
        #expect(line == "The call audio stopped, so only your microphone…")
    }

    @Test func trailingSpacesAndPunctuationAreRemovedBeforeTheEllipsis() {
        let line = MenuText.oneLine("Word one, word two; word three: word four · word five and more words", limit: 29)
        #expect(line == "Word one, word two; word…")
        #expect(MenuText.oneLine("Alpha beta, gamma delta", limit: 13) == "Alpha beta…")
        #expect(MenuText.oneLine("Alpha beta · gamma delta", limit: 14) == "Alpha beta…")
    }

    @Test func lineBreaksBecomeSingleSpacesBetweenTrimmedLines() {
        #expect(MenuText.oneLine("Acme sync\nQ3 plan") == "Acme sync Q3 plan")
        #expect(MenuText.oneLine("  Acme  sync \r\n\n\t Q3 plan \u{2028}") == "Acme  sync Q3 plan")
        let long = "The call audio stopped, so only your\nmicrophone was saved for this meeting"
        #expect(MenuText.oneLine(long) == "The call audio stopped, so only your microphone…")
    }

    @Test func aOneLineTextKeepsItsSpacing() {
        #expect(MenuText.oneLine("  Acme  sync ") == "  Acme  sync ")
    }

    @Test func aSingleLongWordKeepsItsFirstCharacters() {
        let word = String(repeating: "a", count: 60)
        #expect(MenuText.oneLine(word) == String(repeating: "a", count: 47) + "…")
    }
}
