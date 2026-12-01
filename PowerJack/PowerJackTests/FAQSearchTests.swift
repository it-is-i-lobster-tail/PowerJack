import Foundation
import Testing
@testable import PowerJack

@MainActor
struct FAQSearchTests {
    private let documents = [
        FAQSearch.Document(question: "Rest", title: ["rest", "time"], answer: ["strength", "set"]),
        FAQSearch.Document(question: "Strength", title: ["strength", "program"], answer: ["rest"]),
        FAQSearch.Document(question: "Press", title: ["bench", "press"], answer: ["rest"]),
    ]

    private func rank(_ text: String, typos: Bool = false) -> [String] {
        let words = text.split(separator: " ").map { FAQSearch.Word(forms: [String($0)]) }
        return FAQSearch.rank(words, in: documents, allowingTypos: typos)
    }

    @Test("A half-typed last word finds the words it starts, from 2 letters")
    func lastWordIsCompleted() {
        #expect(rank("str") == ["Strength"])
        #expect(rank("pr") == ["Strength", "Press"])
        #expect(rank("s").isEmpty)
    }

    @Test("Earlier words need 3 letters to count as the start of a word")
    func earlierWordsNeedThreeLetters() {
        #expect(rank("pr rest").isEmpty)
        #expect(rank("pre rest") == ["Press"])
    }

    @Test("A word only in an answer drops out when another question has it in the question itself")
    func onlyCloseMatchesAreShown() {
        #expect(rank("strength") == ["Strength"])
        #expect(rank("rest") == ["Rest"])
        #expect(rank("res") == ["Rest"])
        #expect(rank("set") == ["Rest"])
    }

    @Test("Whole words rank above partial ones")
    func wholeWordsRankFirst() {
        let documents = [
            FAQSearch.Document(question: "Program", title: ["program"], answer: []),
            FAQSearch.Document(question: "Pro", title: ["pro"], answer: []),
        ]
        #expect(FAQSearch.rank([FAQSearch.Word(forms: ["pro"])], in: documents, allowingTypos: false) == ["Pro", "Program"])
    }

    @Test("A typo counts only when allowed and only in words of 5 or more letters")
    func typosAreAFallback() {
        #expect(rank("stregth").isEmpty)
        #expect(rank("stregth", typos: true) == ["Strength"])
        #expect(rank("resst", typos: true) == ["Rest"])
        #expect(rank("rast", typos: true).isEmpty)
    }

    @Test("The real FAQ finds strength questions from \"Str\" and from a typo")
    func realFAQ() async {
        let partial = await FAQSearch.shared.questions(for: "Str")
        #expect(partial.first?.localizedStandardContains("strength") == true)
        let typo = await FAQSearch.shared.questions(for: "stregth")
        #expect(typo.first?.localizedStandardContains("strength") == true)
        let lifting = await FAQSearch.shared.questions(for: "lifting")
        #expect(!lifting.isEmpty)
    }
}
