// The Models page's grouping: "Downloaded" on top (model in use first), the
// rest of the catalog below in the existing use-case order; a downloaded model
// is listed only up top.

import XCTest
@testable import PrivoVoiceApp
import PrivoVoiceKit

final class ModelSectionsTests: XCTestCase {

    private func sections(selected: String?, onDisk: Set<String>,
                          matches: @escaping (ModelSpec) -> Bool = { _ in true }) -> [ModelSection] {
        ModelSections.make(selectedID: selected, isOnDisk: { onDisk.contains($0.id) }, matches: matches)
    }

    private func ids(_ section: ModelSection) -> [String] { section.entries.map(\.spec.id) }

    func testModelInUseFirstThenOtherDownloadsInCatalogOrder() throws {
        // Catalog order: parakeet v2, granite 4.1, cohere 2.0 — the one in use leads.
        let onDisk: Set = ["cohere-transcribe-2.0", "parakeet-tdt-0.6b-v2", "granite-speech-4.1-2b-nar"]
        let result = sections(selected: "granite-speech-4.1-2b-nar", onDisk: onDisk)
        let top = try XCTUnwrap(result.first)
        XCTAssertEqual(top.id, ModelSections.downloadedID)
        XCTAssertEqual(top.title, "Downloaded")
        XCTAssertEqual(ids(top), ["granite-speech-4.1-2b-nar", "parakeet-tdt-0.6b-v2", "cohere-transcribe-2.0"])
        XCTAssertTrue(top.entries.allSatisfy { $0.rank == nil }, "no rank badges up top")
    }

    /// A downloaded model shows once, up top; every catalog model is still
    /// reachable (a not-downloaded model may sit in several use cases, as before).
    func testDownloadedModelsAppearOnlyOnTopAndNothingIsUnreachable() {
        let onDisk: Set = ["cohere-transcribe-2.0", "parakeet-tdt-0.6b-v2"]
        let result = sections(selected: "cohere-transcribe-2.0", onDisk: onDisk)
        for id in onDisk {
            XCTAssertEqual(result.flatMap(ids).filter { $0 == id }.count, 1, id)
        }
        XCTAssertEqual(Set(result.flatMap(ids)), Set(ModelCatalog.all.map(\.id)), "nothing unreachable")
    }

    func testBelowTheTopKeepsTheUseCaseOrderAndRanks() {
        let onDisk: Set = ["parakeet-tdt-0.6b-v2"]
        let result = sections(selected: "parakeet-tdt-0.6b-v2", onDisk: onDisk)
        let none = sections(selected: nil, onDisk: [])

        // Same use-case sections in the same order (after the top one), with
        // the downloaded model taken out and everyone else's rank unchanged.
        XCTAssertEqual(result.dropFirst().map(\.id), none.map(\.id))
        for (with, without) in zip(result.dropFirst(), none) {
            let expected = without.entries.filter { !onDisk.contains($0.spec.id) }
            XCTAssertEqual(ids(with), expected.map(\.spec.id), with.id)
            XCTAssertEqual(with.entries.map(\.rank), expected.map(\.rank), with.id)
        }
        XCTAssertEqual(none.last?.id, ModelSections.moreModelsID)
    }

    func testNothingDownloadedOmitsTheTopSection() {
        let result = sections(selected: "parakeet-tdt-0.6b-v2", onDisk: [])
        XCTAssertFalse(result.contains { $0.id == ModelSections.downloadedID })
        XCTAssertEqual(result.first?.id, UseCaseCatalog.all.first?.id)
    }

    func testSelectedButNotDownloadedIsNotOnTop() throws {
        let result = sections(selected: "whisper-small", onDisk: ["parakeet-tdt-0.6b-v2"])
        XCTAssertEqual(try XCTUnwrap(result.first).entries.map(\.spec.id), ["parakeet-tdt-0.6b-v2"])
    }

    func testFilterAppliesToEverySectionAndDropsEmptyOnes() {
        let onDisk: Set = ["cohere-transcribe-2.0", "parakeet-tdt-0.6b-v2"]
        let result = sections(selected: "cohere-transcribe-2.0", onDisk: onDisk,
                              matches: { $0.id.hasPrefix("parakeet") })
        XCTAssertEqual(result.first.map(ids), ["parakeet-tdt-0.6b-v2"])
        XCTAssertTrue(result.flatMap(ids).allSatisfy { $0.hasPrefix("parakeet") })
        XCTAssertTrue(result.allSatisfy { !$0.entries.isEmpty })

        let nothing = sections(selected: nil, onDisk: onDisk, matches: { _ in false })
        XCTAssertTrue(nothing.isEmpty)
    }
}
