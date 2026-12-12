// Test scratch space: every file a test writes lives under ONE parent,
// `<temp>/privovoice-tests/`, in a fresh folder that is removed when the test
// ends (pass, fail or throw). The first use in a process also removes children
// of that parent older than 24 hours: leftovers of a crashed or killed run.
// Nothing newer and nothing outside the parent is ever touched, so test
// processes running at the same time don't disturb each other.
//
// The same file is in each test target (a few lines beat a support target).

import Foundation
import XCTest

enum TestScratch {
    /// `<temp>/privovoice-tests/`, created (and swept of stale leftovers) on first use.
    static let root: URL = {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "privovoice-tests", directoryHint: .isDirectory)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        let children = (try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for child in children {
            guard let modified = try? child.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate, modified < cutoff else { continue }
            try? fm.removeItem(at: child)
        }
        return root
    }()

    /// Let main-actor work the test queued run first (a debounced save is a
    /// `Task { @MainActor in saveNow() }`), so nothing writes into the folder
    /// after it is removed. The main queue is FIFO; two rounds also cover a
    /// save that queues one more hop.
    static func drainMainQueue() {
        guard Thread.isMainThread else { return }
        for _ in 0..<2 {
            let drained = XCTestExpectation(description: "main queue drained")
            DispatchQueue.main.async { drained.fulfill() }
            _ = XCTWaiter().wait(for: [drained], timeout: 5)
        }
    }
}

extension XCTestCase {
    /// A fresh folder `<temp>/privovoice-tests/<prefix>-<uuid>/`, not created yet,
    /// removed with everything in it when this test ends.
    func scratchDirectory(_ prefix: String = "scratch") -> URL {
        let dir = TestScratch.root.appending(
            path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        addTeardownBlock {
            TestScratch.drainMainQueue()
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    /// `<fresh scratch folder>/<name>` (not created), removed when this test ends.
    func scratchFile(_ name: String, prefix: String = "scratch") -> URL {
        scratchDirectory(prefix).appending(path: name)
    }
}
