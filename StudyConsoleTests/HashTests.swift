import Testing
@testable import StudyConsole

/// Parity with the web app: values computed by running lib/srs.ts and lib/present.ts in node.
struct HashTests {
    @Test func fnv1aMatchesTheWeb() {
        #expect(Hash.fnv1a("") == 2166136261)
        #expect(Hash.fnv1a("1d3ff32acfbf") == 2882619726)
        #expect(Hash.fnv1a("😀") == 3409036472) // UTF-16 code units, not scalars
    }

    @Test func seedFromMatchesTheWeb() {
        #expect(Hash.seedFrom("3005ce1d4521") == 2092524470)
        #expect(Hash.seedFrom("3005ce1d4521", salt: 7) == 677042225)
    }

    @Test func permuteTreatsAZeroKeyAsOne() {
        #expect(Hash.permute(4, key: 0) == Hash.permute(4, key: 1))
        #expect(Hash.permute(4, key: 0).sorted() == [0, 1, 2, 3])
    }
}
