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

    @Test func aSingleLongWordKeepsItsFirstCharacters() {
        let word = String(repeating: "a", count: 60)
        #expect(MenuText.oneLine(word) == String(repeating: "a", count: 47) + "…")
    }

    @Test func aLineBreakAndTheSpaceAroundItBecomeOneSpace() {
        #expect(MenuText.oneLine("Acme sync\nQ4 planning") == "Acme sync Q4 planning")
        #expect(MenuText.oneLine("Acme \r\n\t sync\u{2028}notes\n\nend") == "Acme sync notes end")
        #expect(MenuText.oneLine("Alpha\nbeta gamma delta", limit: 13) == "Alpha beta…")
    }

    @Test func aTitleOnOneLineKeepsItsSpacing() {
        #expect(MenuText.oneLine("Acme  Q4 ") == "Acme  Q4 ")
        #expect(MenuText.oneLine(" Acme\tQ4") == " Acme\tQ4")
    }
}
