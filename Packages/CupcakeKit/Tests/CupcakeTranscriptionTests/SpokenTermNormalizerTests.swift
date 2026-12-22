import Testing

@testable import CupcakeTranscription

@Suite("SpokenTermNormalizer")
struct SpokenTermNormalizerTests {
    private let terms = ["RAB32", "RAB8A", "RAB10", "LRRK2", "Phos-tag", "lysate"]

    @Test("spaced, hyphenated and spelled-out gene names become the exact hint term")
    func rewritesGeneNames() {
        #expect(SpokenTermNormalizer.normalize("We knocked down Rab 32 and Rab 8a.", terms: terms) == "We knocked down RAB32 and RAB8A.")
        #expect(SpokenTermNormalizer.normalize("Load rab thirty two and rab eight a.", terms: terms) == "Load RAB32 and RAB8A.")
        #expect(SpokenTermNormalizer.normalize("RAB-10 and Rab10 lysate", terms: terms) == "RAB10 and RAB10 lysate")
        #expect(SpokenTermNormalizer.normalize("L R R K two phosphorylates it", terms: terms) == "LRRK2 phosphorylates it")
        #expect(SpokenTermNormalizer.normalize("on a phos tag gel", terms: terms) == "on a Phos-tag gel")
    }

    @Test("spoken forms map arbitrary phrasing to the term")
    func appliesSpokenForms() {
        let text = SpokenTermNormalizer.normalize("the lark two inhibitor", terms: terms, spokenForms: ["lark two": "LRRK2"])
        #expect(text == "the LRRK2 inhibitor")
    }

    @Test("ordinary text, punctuation boundaries and plain words are left alone")
    func leavesOrdinaryTextAlone() {
        #expect(SpokenTermNormalizer.normalize("Step 3 then Lysate.", terms: terms) == "Step 3 then Lysate.")
        #expect(SpokenTermNormalizer.normalize("Add rab, 32 more", terms: terms) == "Add rab, 32 more")
        #expect(SpokenTermNormalizer.normalize("round 32 and rub 8", terms: terms) == "round 32 and rub 8")
        #expect(SpokenTermNormalizer.normalize("thirty two samples", terms: terms) == "thirty two samples")
        #expect(SpokenTermNormalizer.normalize("anything", terms: []) == "anything")
    }
}
