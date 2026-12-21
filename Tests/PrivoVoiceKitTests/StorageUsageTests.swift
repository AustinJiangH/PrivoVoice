// Storage page logic against fake folder trees: what is measured, how sizes
// are counted (no symlinks followed), and the delete guard that keeps cache
// clearing inside this app's Core AI cache folders.

import XCTest
import Foundation
@testable import PrivoVoiceKit

final class StorageUsageTests: XCTestCase {
    private let bundleID = "com.privovoice.app"
    private let currentBuild = "26C62"

    private struct Tree {
        let root: URL
        let locations: StorageLocations
        var cacheRoot: URL { locations.coreAICacheRoot }
        func cache(_ build: String, _ bundle: String) -> URL {
            cacheRoot.appending(path: build, directoryHint: .isDirectory)
                .appending(path: bundle, directoryHint: .isDirectory)
        }
    }

    private func write(_ bytes: Int, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
    }

    /// Models (one current, one legacy build), a formatter, caches for this
    /// build + an older one + another app's, and app data.
    private func makeTree(bundleID: String? = "com.privovoice.app") throws -> Tree {
        let root = scratchDirectory("storage")
        let models = root.appending(path: "models", directoryHint: .isDirectory)
        let locations = StorageLocations(
            modelsDirectory: models,
            formatterRoot: root.appending(path: "Formatters", directoryHint: .isDirectory),
            coreAICacheRoot: root.appending(path: "coreai-cache", directoryHint: .isDirectory),
            bundleIdentifier: bundleID,
            currentOSBuild: currentBuild,
            supportDirectory: root.appending(path: "Support", directoryHint: .isDirectory))
        let tree = Tree(root: root, locations: locations)

        let spec = try XCTUnwrap(ModelCatalog.all.first)
        try write(10_000, to: models.appending(path: spec.assetName).appending(path: "weights.bin"))
        if let legacySpec = ModelCatalog.all.first(where: { !$0.legacyAssetNames.isEmpty }),
           let legacy = legacySpec.legacyAssetNames.first {
            try write(5_000, to: models.appending(path: legacy).appending(path: "old.bin"))
        }
        try write(7_000, to: locations.formatterRoot.appending(path: "slug/model.safetensors"))
        for (build, bundle) in [(currentBuild, self.bundleID), ("26B40", self.bundleID),
                                ("26A10", self.bundleID), (currentBuild, "com.other.app")] {
            for entry in ["aaa", "bbb"] {
                try write(20_000, to: tree.cache(build, bundle)
                    .appending(path: "\(entry)/variant/model.aimodelx/blob"))
            }
        }
        try write(1_000, to: locations.supportDirectory.appending(path: "dictations.json"))
        try write(500, to: locations.supportDirectory.appending(path: "settings.json"))
        return tree
    }

    // MARK: Scan

    func testScanReportsEachCategoryAndTotal() throws {
        let tree = try makeTree()
        let report = StorageScanner.scan(tree.locations)

        let spec = try XCTUnwrap(ModelCatalog.all.first)
        let current = try XCTUnwrap(report.speechModels.first { $0.modelID == spec.id && !$0.isLegacyBuild })
        XCTAssertGreaterThanOrEqual(current.item.bytes, 10_000)
        if ModelCatalog.all.contains(where: { !$0.legacyAssetNames.isEmpty }) {
            XCTAssertTrue(report.speechModels.contains { $0.isLegacyBuild })
        }
        XCTAssertGreaterThanOrEqual(report.formatter?.bytes ?? 0, 7_000)

        XCTAssertEqual(report.currentCache?.osBuild, currentBuild)
        XCTAssertEqual(report.currentCache?.entryCount, 2)
        XCTAssertGreaterThanOrEqual(report.currentCache?.item.bytes ?? 0, 40_000)
        XCTAssertEqual(report.staleCaches.map(\.osBuild), ["26A10", "26B40"])
        XCTAssertEqual(report.staleCacheEntryCount, 4)
        // Another app's cache is never reported.
        XCTAssertFalse(report.allCaches.contains { $0.item.url.path.contains("com.other.app") })

        XCTAssertGreaterThanOrEqual(report.appData?.bytes ?? 0, 1_500)
        XCTAssertEqual(report.totalBytes,
                       report.speechModelBytes + (report.formatter?.bytes ?? 0)
                       + report.cacheBytes + (report.appData?.bytes ?? 0))
    }

    func testScanOfEmptyLocationsIsEmpty() {
        let root = scratchDirectory("storage-empty")
        let locations = StorageLocations(
            modelsDirectory: root.appending(path: "m"), formatterRoot: root.appending(path: "f"),
            coreAICacheRoot: root.appending(path: "c"), bundleIdentifier: bundleID,
            currentOSBuild: currentBuild, supportDirectory: root.appending(path: "s"))
        let report = StorageScanner.scan(locations)
        XCTAssertEqual(report, StorageReport())
        XCTAssertEqual(report.totalBytes, 0)
    }

    func testNoBundleIdentifierReportsNoCache() throws {
        let tree = try makeTree(bundleID: nil)
        let report = StorageScanner.scan(tree.locations)
        XCTAssertNil(report.currentCache)
        XCTAssertTrue(report.staleCaches.isEmpty)
    }

    func testSizesFollowNoSymlinks() throws {
        let root = scratchDirectory("storage-links")
        let outside = root.appending(path: "outside", directoryHint: .isDirectory)
        try write(1_000_000, to: outside.appending(path: "big.bin"))
        let measured = root.appending(path: "measured", directoryHint: .isDirectory)
        try write(4_096, to: measured.appending(path: "small.bin"))
        try FileManager.default.createSymbolicLink(
            at: measured.appending(path: "dir-link"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(
            at: measured.appending(path: "file-link"), withDestinationURL: outside.appending(path: "big.bin"))

        let size = StorageScanner.allocatedSize(of: measured)
        XCTAssertGreaterThan(size, 0)
        XCTAssertLessThan(size, 100_000, "linked folders/files must not be counted")
        // A symlinked root counts as the link only.
        let rootLink = root.appending(path: "root-link")
        try FileManager.default.createSymbolicLink(at: rootLink, withDestinationURL: outside)
        XCTAssertLessThan(StorageScanner.allocatedSize(of: rootLink), 100_000)
        // A symlinked build folder in the cache is skipped altogether.
        XCTAssertGreaterThanOrEqual(StorageScanner.allocatedSize(of: outside), 1_000_000)
    }

    func testSymlinkedBuildFolderIsNotReported() throws {
        let tree = try makeTree()
        let elsewhere = tree.root.appending(path: "elsewhere", directoryHint: .isDirectory)
        try write(100, to: elsewhere.appending(path: bundleID).appending(path: "x/blob"))
        try FileManager.default.createSymbolicLink(
            at: tree.cacheRoot.appending(path: "26Z99"), withDestinationURL: elsewhere)
        let builds = StorageScanner.cacheFolders(tree.locations).map(\.osBuild)
        XCTAssertFalse(builds.contains("26Z99"))
    }

    func testOSBuildIsKnown() {
        let build = StorageLocations.osBuild()
        XCTAssertNotNil(build)
        XCTAssertFalse(build?.isEmpty ?? true)
        XCTAssertFalse(build?.contains("\0") ?? true)
    }

    // MARK: Guard

    func testStrictlyInsideComparesWholeComponents() {
        let root = URL(fileURLWithPath: "/a/b", isDirectory: true)
        XCTAssertTrue(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b/c"), root: root))
        XCTAssertTrue(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b/c/d/"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b/"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/bc/d"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b/../c"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/a/b/c/../../x"), root: root))
        XCTAssertFalse(StorageGuard.isStrictlyInside(URL(fileURLWithPath: "/"), root: root))
    }

    func testPlainComponent() {
        XCTAssertTrue(StorageGuard.isPlainComponent("26C62"))
        XCTAssertTrue(StorageGuard.isPlainComponent("com.privovoice.app"))
        for bad in ["", ".", "..", "a/b", "/"] {
            XCTAssertFalse(StorageGuard.isPlainComponent(bad), bad)
        }
    }

    func testGuardAcceptsOnlyThisAppsCacheFolders() throws {
        let tree = try makeTree()
        let locations = tree.locations
        XCTAssertNoThrow(try StorageGuard.validateCacheDeletion(tree.cache(currentBuild, bundleID),
                                                                locations: locations))
        XCTAssertNoThrow(try StorageGuard.validateCacheDeletion(tree.cache("26B40", bundleID),
                                                                locations: locations))

        let refused: [URL] = [
            tree.cacheRoot,                                                    // the root itself
            tree.cacheRoot.appending(path: currentBuild),                      // a whole build folder
            tree.cache(currentBuild, "com.other.app"),                         // another app
            tree.cache(currentBuild, bundleID).appending(path: "aaa"),         // one entry inside
            tree.cache(currentBuild, bundleID).appending(path: "aaa/variant"), // one variant inside
            tree.locations.modelsDirectory,                                    // models
            tree.locations.supportDirectory,                                   // app data
            tree.root,
            URL(fileURLWithPath: "/"),
            FileManager.default.homeDirectoryForCurrentUser,
            // Traversal out of the root, standardized away.
            tree.cacheRoot.appending(path: "26C62/../../models/\(bundleID)"),
            tree.cacheRoot.appending(path: "../\(currentBuild)/\(bundleID)"),
        ]
        for url in refused {
            XCTAssertThrowsError(try StorageGuard.validateCacheDeletion(url, locations: locations),
                                 url.path)
        }
    }

    func testGuardRefusesWithoutBundleIdentifier() throws {
        let tree = try makeTree(bundleID: nil)
        XCTAssertThrowsError(try StorageGuard.validateCacheDeletion(
            tree.cache(currentBuild, bundleID), locations: tree.locations))
    }

    func testGuardRefusesSymlinkedBuildFolderPointingOutside() throws {
        let tree = try makeTree()
        let elsewhere = tree.root.appending(path: "elsewhere", directoryHint: .isDirectory)
        let victim = elsewhere.appending(path: bundleID).appending(path: "keep.bin")
        try write(100, to: victim)
        try FileManager.default.createSymbolicLink(
            at: tree.cacheRoot.appending(path: "26Z99"), withDestinationURL: elsewhere)
        let target = tree.cache("26Z99", bundleID)
        XCTAssertThrowsError(try StorageGuard.validateCacheDeletion(target, locations: tree.locations))
        XCTAssertThrowsError(try StorageGuard.removeCaches([target], locations: tree.locations))
        XCTAssertTrue(FileManager.default.fileExists(atPath: victim.path))
    }

    func testRemoveCachesIsAllOrNothing() throws {
        let tree = try makeTree()
        let good = tree.cache(currentBuild, bundleID)
        let bad = tree.cache(currentBuild, "com.other.app")
        XCTAssertThrowsError(try StorageGuard.removeCaches([good, bad], locations: tree.locations))
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
    }

    // MARK: Actions

    func testRemoveAllCachesDeletesOnlyThisAppsFolders() throws {
        let tree = try makeTree()
        let removed = try StorageGuard.removeAllCaches(tree.locations)
        XCTAssertEqual(Set(removed.map(\.lastPathComponent)), [bundleID])
        XCTAssertEqual(removed.count, 3)
        let fm = FileManager.default
        for build in [currentBuild, "26B40", "26A10"] {
            XCTAssertFalse(fm.fileExists(atPath: tree.cache(build, bundleID).path))
            // The build folder itself (shared with other apps) stays.
            XCTAssertTrue(fm.fileExists(atPath: tree.cacheRoot.appending(path: build).path))
        }
        XCTAssertTrue(fm.fileExists(atPath: tree.cache(currentBuild, "com.other.app").path))
        // Nothing else was touched.
        XCTAssertFalse(StorageScanner.scan(tree.locations).speechModels.isEmpty)
        XCTAssertNotNil(StorageScanner.scan(tree.locations).formatter)
        XCTAssertNotNil(StorageScanner.scan(tree.locations).appData)
        XCTAssertNil(StorageScanner.scan(tree.locations).currentCache)
    }

    func testRemoveStaleCachesKeepsTheCurrentBuild() throws {
        let tree = try makeTree()
        let removed = try StorageGuard.removeStaleCaches(tree.locations)
        XCTAssertEqual(removed.count, 2)
        let report = StorageScanner.scan(tree.locations)
        XCTAssertEqual(report.currentCache?.osBuild, currentBuild)
        XCTAssertEqual(report.currentCache?.entryCount, 2)
        XCTAssertTrue(report.staleCaches.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tree.cache(currentBuild, "com.other.app").path))
    }

    func testCacheDirectoryRejectsOddNames() throws {
        let tree = try makeTree()
        XCTAssertNil(tree.locations.cacheDirectory(osBuild: ".."))
        XCTAssertNil(tree.locations.cacheDirectory(osBuild: "a/b"))
        var odd = tree.locations
        odd.bundleIdentifier = "../evil"
        XCTAssertNil(odd.cacheDirectory(osBuild: currentBuild))
        XCTAssertEqual(tree.locations.cacheDirectory(osBuild: currentBuild)?.standardizedFileURL,
                       tree.cache(currentBuild, bundleID).standardizedFileURL)
    }
}
