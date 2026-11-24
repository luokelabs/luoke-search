import Foundation
import Testing
@testable import LuokeSearchKit

/// Pictures of one kind come together (`Searcher.companions`). Numbers from `evals/categories.json` (2026-11-23).
struct CompanionTests {
    let floor = Searcher.cosineFloors["embeddinggemma-2/1"]!

    func run(_ rows: [(Int64, Double, Double, String)], floor: Double? = nil) -> Set<Int64> {
        var best: [Int64: (z: Double, segment: Int64, modality: String)] = [:]
        var cosines: [Int64: Double] = [:]
        for (item, z, cosine, modality) in rows {
            best[item] = (z, item, modality)
            cosines[item] = cosine
        }
        return Searcher.companions(best, cosines, floor: floor ?? self.floor)
    }

    /// 「鸟」: a drawn bird stands out; the penguin and the owl are as close but under two deviations, and come too.
    /// The nest, further off, and a note as close as the birds (not a picture) don't.
    @Test func birdsComeWithTheBirdThatStandsOut() {
        let found = run([(1, 2.22, 0.707, "image"), (2, 1.21, 0.680, "image"), (3, 1.60, 0.688, "image"),
                         (4, 1.30, 0.637, "image"), (5, 1.50, 0.690, "text")])
        #expect(found == [2, 3])
    }

    /// 「猫」: the parrot stands out (z 2.0) but isn't clearly close (0.651): nothing comes with it.
    @Test func noLeaderNoCompany() {
        #expect(run([(1, 2.00, 0.651, "image"), (2, 1.90, 0.645, "image"), (3, 1.80, 0.640, "image")]).isEmpty)
    }

    /// As close, but hardly standing out at all (under one deviation): not company.
    @Test func companyStillStandsOutALittle() {
        #expect(run([(1, 2.40, 0.707, "image"), (2, 0.90, 0.690, "image")]).isEmpty)
    }

    /// Below the floor, or in a vector space with no floor measured: nothing.
    @Test func floorAndUnmeasuredSpaces() {
        #expect(run([(1, 2.40, 0.700, "image"), (2, 1.50, 0.665, "image")], floor: 0.67).isEmpty)
        #expect(run([(1, 2.40, 0.707, "image"), (2, 1.50, 0.690, "image")], floor: -.infinity).isEmpty)
    }
}
