import XCTest
@testable import WhisperHotLib

/// Tests for WordReplacement.apply / applyAll, the post-STT find-and-replace
/// pass that fixes common Russian/English tech term mis-transcriptions.
final class WordReplacementTests: XCTestCase {

    // MARK: - Single replacement

    func testApplyReplacesExactMatch() {
        let r = WordReplacement(from: "foo", to: "bar")
        XCTAssertEqual(r.apply(to: "foo"), "bar")
    }

    func testApplyIsCaseInsensitive() {
        let r = WordReplacement(from: "foo", to: "bar")
        XCTAssertEqual(r.apply(to: "FOO Foo fOo"), "bar bar bar")
    }

    /// The defaults are Russian terms; the case-insensitive contract MUST hold
    /// for Cyrillic uppercase too, not just ASCII. Locks in unicode-aware
    /// matching so a future switch to a non-Foundation matcher cannot
    /// silently regress on `ДЕПЛОЙ` / `КОММИТ` etc.
    func testApplyIsCaseInsensitiveForCyrillic() {
        let r = WordReplacement(from: "деплой", to: "deploy")
        XCTAssertEqual(r.apply(to: "Запустил ДЕПЛОЙ"), "Запустил deploy")
    }

    func testApplyReplacesAllOccurrences() {
        let r = WordReplacement(from: "x", to: "y")
        XCTAssertEqual(r.apply(to: "x, x! xxx x"), "y, y! xxx y")
    }

    func testApplyEmptyFromIsNoOp() {
        let r = WordReplacement(from: "", to: "anything")
        XCTAssertEqual(r.apply(to: "untouched text"), "untouched text")
    }

    func testApplyEmptyToDeletesMatch() {
        let r = WordReplacement(from: "noise", to: "")
        XCTAssertEqual(r.apply(to: "before noise after"), "before  after")
    }

    func testApplyPreservesNonMatchingText() {
        let r = WordReplacement(from: "коммит", to: "commit")
        XCTAssertEqual(
            r.apply(to: "Сделай коммит и пуш"),
            "Сделай commit и пуш"
        )
    }

    // MARK: - applyAll

    func testApplyAllEmptyListReturnsOriginal() {
        let result = WordReplacement.applyAll([], to: "untouched")
        XCTAssertEqual(result, "untouched")
    }

    func testApplyAllRunsRulesInOrder() {
        // Order matters for chained replacements: a→b, b→c should yield c.
        let rules = [
            WordReplacement(from: "a", to: "b"),
            WordReplacement(from: "b", to: "c"),
        ]
        XCTAssertEqual(WordReplacement.applyAll(rules, to: "a"), "c")
    }

    func testApplyAllOnDefaultsTransformsRussianTechTerms() {
        // Exact-equality assertion catches drift more reliably than contains().
        let raw = "Сделай коммит, потом пуш и деплой"
        let result = WordReplacement.applyAll(WordReplacement.defaults, to: raw)
        XCTAssertEqual(result, "Сделай commit, потом push и deploy")
    }

    func testApplyAllPreservesUnaffectedText() {
        let rules = [WordReplacement(from: "foo", to: "bar")]
        let text = "no match here"
        XCTAssertEqual(WordReplacement.applyAll(rules, to: text), text)
    }

    func testDefaultRulesPreserveRussianWordsAndHyphenatedCompounds() {
        let raw = "Пушка, пульт, кодексы, пуш-уведомление, супер‑пуш, пуш2, а_пуш. ПУШ—пул!"
        XCTAssertEqual(WordReplacement.applyAll(WordReplacement.defaults, to: raw),
                       "Пушка, пульт, кодексы, пуш-уведомление, супер‑пуш, пуш2, а_пуш. push—pull!")
    }

    func testLongerPhrasesAndExplicitHyphenatedRulesWin() {
        let rules = [
            WordReplacement(from: "код", to: "code"),
            WordReplacement(from: "ревью", to: "review"),
            WordReplacement(from: "код ревью", to: "CR"),
            WordReplacement(from: "код-ревью", to: "CR")
        ]
        XCTAssertEqual(WordReplacement.applyAll(rules, to: "код, КОД РЕВЬЮ, код-ревью и ревью"),
                       "code, CR, CR и review")
    }

    func testOverlappingPhrasesWithDifferentStartsUseLongestMatch() {
        let rules = [
            WordReplacement(from: "код", to: "code"),
            WordReplacement(from: "код ревью", to: "CR"),
            WordReplacement(from: "ревью запроса изменений", to: "PR review")
        ]
        XCTAssertEqual(WordReplacement.applyAll(rules, to: "код ревью запроса изменений"),
                       "code PR review")
        XCTAssertEqual(WordReplacement.applyAll(WordReplacement.defaults, to: "пул-реквест, ПУЛ РЕКВЕСТ, пул"),
                       "pull request, pull request, pull")
        let repeated = [WordReplacement(from: "x x", to: "pair"), WordReplacement(from: "one x", to: "first")]
        XCTAssertEqual(WordReplacement.applyAll(repeated, to: "one x x x"), "first pair")
    }

    func testCustomRulesPreserveLiteralPunctuationAndUserOrder() {
        let rules = [
            WordReplacement(from: "имя", to: "C++"),
            WordReplacement(from: "C++", to: #"$1\path"#)
        ]
        XCTAssertEqual(WordReplacement.applyAll(rules, to: "(имя)"), #"($1\path)"#)
        XCTAssertEqual(WordReplacement(from: "...", to: "…").apply(to: "да..."), "да…")
    }

    func testCombiningMarksRemainPartOfWordAndEquivalentSpellingsMatch() {
        let rule = WordReplacement(from: "café", to: "coffee")
        XCTAssertEqual(rule.apply(to: "CAFE\u{301}, cafés"), "coffee, cafés")
    }
}
