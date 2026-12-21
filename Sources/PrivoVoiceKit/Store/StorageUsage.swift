// Disk usage of everything PrivoVoice keeps on this Mac, and the one thing the
// Storage page may delete: this app's Core AI model cache.
//
//   • Speech models — `<modelsDirectory>/<assetName>` per catalog model (and
//     superseded builds under `legacyAssetNames`), as `ModelStore` finds them.
//   • The formatter — `FormatterStore.defaultRootDirectory` (snapshot +
//     any staging leftovers).
//   • Core AI's compiled-model cache — `~/Library/Application Support/
//     coreai-cache/<OS build>/<bundle id>/`. Core AI prepares (specializes)
//     each model for this Mac on first load and keeps the result there, keyed
//     by the macOS build: after a macOS update the old build's folder is never
//     read again. Only this app's own bundle id is ever looked at.
//   • App data — `AppInfo.supportDirectory` (dictation log, usage, settings).
//
// Everything here is pure and synchronous so it can run off the main thread
// and be tested against fake folder trees: `StorageLocations` names the roots,
// `StorageScanner` measures them, `StorageGuard` decides what may be deleted.

import Darwin
import Foundation

// MARK: - Locations

/// The folders the Storage page reads, resolved once per scan.
public struct StorageLocations: Sendable, Equatable {
    /// Where speech models are installed (`AppSettings.modelsDirectory`).
    public var modelsDirectory: URL
    /// The formatter store's root (`FormatterStore.defaultRootDirectory`).
    public var formatterRoot: URL
    /// `~/Library/Application Support/coreai-cache`: one folder per macOS build.
    public var coreAICacheRoot: URL
    /// This app's bundle id — the only per-app cache folder ever touched.
    /// `nil` when unknown (an unbundled `swift run`): no cache is reported.
    public var bundleIdentifier: String?
    /// The running macOS build (`kern.osversion`, e.g. "26C62").
    public var currentOSBuild: String?
    /// The app's support folder (dictation log, usage totals, settings).
    public var supportDirectory: URL

    public init(modelsDirectory: URL, formatterRoot: URL, coreAICacheRoot: URL,
                bundleIdentifier: String?, currentOSBuild: String?, supportDirectory: URL) {
        self.modelsDirectory = modelsDirectory
        self.formatterRoot = formatterRoot
        self.coreAICacheRoot = coreAICacheRoot
        self.bundleIdentifier = bundleIdentifier
        self.currentOSBuild = currentOSBuild
        self.supportDirectory = supportDirectory
    }

    /// The running app's real locations, with `modelsDirectory` from settings.
    @MainActor
    public static func current(modelsDirectory: URL) -> StorageLocations {
        StorageLocations(
            modelsDirectory: modelsDirectory,
            formatterRoot: FormatterStore.defaultRootDirectory,
            coreAICacheRoot: defaultCoreAICacheRoot,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            currentOSBuild: osBuild(),
            supportDirectory: AppInfo.supportDirectory)
    }

    /// `~/Library/Application Support/coreai-cache`.
    public static var defaultCoreAICacheRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        return base.appending(path: "coreai-cache", directoryHint: .isDirectory)
    }

    /// The macOS build string (`sysctl kern.osversion`), e.g. "26C62".
    public static func osBuild() -> String? {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else { return nil }
        let build = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return build.isEmpty ? nil : build
    }

    /// This app's cache folder for macOS build `osBuild`, or `nil` when either
    /// name isn't a plain single path component.
    public func cacheDirectory(osBuild: String) -> URL? {
        guard let bundleIdentifier,
              StorageGuard.isPlainComponent(osBuild),
              StorageGuard.isPlainComponent(bundleIdentifier) else { return nil }
        return coreAICacheRoot
            .appending(path: osBuild, directoryHint: .isDirectory)
            .appending(path: bundleIdentifier, directoryHint: .isDirectory)
    }
}

// MARK: - Report

/// One measured folder.
public struct StorageItem: Sendable, Equatable, Identifiable {
    public var id: String { url.path }
    public var url: URL
    /// Allocated bytes on disk.
    public var bytes: Int64

    public init(url: URL, bytes: Int64) {
        self.url = url
        self.bytes = bytes
    }
}

/// A downloaded speech model.
public struct StorageModelItem: Sendable, Equatable, Identifiable {
    public var id: String { item.url.path }
    public var modelID: String
    public var displayName: String
    /// A build from an earlier release (this version can't load it).
    public var isLegacyBuild: Bool
    public var item: StorageItem
}

/// One macOS build's cache folder for this app.
///
/// Core AI keeps one top-level folder per compiled asset (a hash of the model
/// path; one speech model can have several), each holding one compiled variant
/// per placement/options. Those hashes can't be mapped back to models
/// reliably, so the cache is reported as a whole: its size and how many
/// compiled entries it holds. It is only ever cleared as a whole, too —
/// deleting single entries inside Core AI's cache has caused failed loads
/// and wrong cache hits.
public struct StorageCacheItem: Sendable, Equatable, Identifiable {
    public var id: String { osBuild }
    public var osBuild: String
    public var item: StorageItem
    /// Compiled entries (top-level folders) in this cache.
    public var entryCount: Int
}

/// Everything the Storage page shows.
public struct StorageReport: Sendable, Equatable {
    public var speechModels: [StorageModelItem]
    /// The formatter folder, `nil` when it doesn't exist.
    public var formatter: StorageItem?
    /// This app's cache for the running macOS build, `nil` when absent.
    public var currentCache: StorageCacheItem?
    /// This app's caches for other macOS builds (stale after an update).
    public var staleCaches: [StorageCacheItem]
    /// The app's support folder, `nil` when it doesn't exist.
    public var appData: StorageItem?

    public var speechModelBytes: Int64 { speechModels.reduce(0) { $0 + $1.item.bytes } }
    public var staleCacheBytes: Int64 { staleCaches.reduce(0) { $0 + $1.item.bytes } }
    public var staleCacheEntryCount: Int { staleCaches.reduce(0) { $0 + $1.entryCount } }
    public var cacheBytes: Int64 { (currentCache?.item.bytes ?? 0) + staleCacheBytes }
    public var totalBytes: Int64 {
        speechModelBytes + (formatter?.bytes ?? 0) + cacheBytes + (appData?.bytes ?? 0)
    }
    /// Every cache folder of this app, current build first.
    public var allCaches: [StorageCacheItem] { (currentCache.map { [$0] } ?? []) + staleCaches }

    public init(speechModels: [StorageModelItem] = [], formatter: StorageItem? = nil,
                currentCache: StorageCacheItem? = nil, staleCaches: [StorageCacheItem] = [],
                appData: StorageItem? = nil) {
        self.speechModels = speechModels
        self.formatter = formatter
        self.currentCache = currentCache
        self.staleCaches = staleCaches
        self.appData = appData
    }
}

// MARK: - Scanner

public enum StorageScanner {
    /// Measure everything under `locations`. Blocking file-system work: call
    /// off the main thread.
    public static func scan(_ locations: StorageLocations,
                            catalog: [ModelSpec] = ModelCatalog.all) -> StorageReport {
        var report = StorageReport()

        for spec in catalog {
            let current = locations.modelsDirectory
                .appending(path: spec.assetName, directoryHint: .isDirectory)
            if isRealDirectory(current) {
                report.speechModels.append(StorageModelItem(
                    modelID: spec.id, displayName: spec.displayName, isLegacyBuild: false,
                    item: StorageItem(url: current, bytes: allocatedSize(of: current))))
            }
            for legacy in spec.legacyAssetNames {
                let url = locations.modelsDirectory.appending(path: legacy, directoryHint: .isDirectory)
                if isRealDirectory(url) {
                    report.speechModels.append(StorageModelItem(
                        modelID: spec.id, displayName: spec.displayName, isLegacyBuild: true,
                        item: StorageItem(url: url, bytes: allocatedSize(of: url))))
                }
            }
        }

        if isRealDirectory(locations.formatterRoot) {
            report.formatter = StorageItem(url: locations.formatterRoot,
                                           bytes: allocatedSize(of: locations.formatterRoot))
        }

        for cache in cacheFolders(locations) {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: cache.url.path))?
                .filter { !$0.hasPrefix(".") }.count ?? 0
            let entry = StorageCacheItem(osBuild: cache.osBuild,
                                         item: StorageItem(url: cache.url, bytes: allocatedSize(of: cache.url)),
                                         entryCount: entries)
            if cache.osBuild == locations.currentOSBuild {
                report.currentCache = entry
            } else {
                report.staleCaches.append(entry)
            }
        }

        if isRealDirectory(locations.supportDirectory) {
            report.appData = StorageItem(url: locations.supportDirectory,
                                         bytes: allocatedSize(of: locations.supportDirectory))
        }
        return report
    }

    /// This app's cache folder under every macOS-build folder of the Core AI
    /// cache root that has one, sorted by build. Symlinks are skipped (never
    /// followed), and only this app's bundle id is looked at.
    public static func cacheFolders(_ locations: StorageLocations) -> [(osBuild: String, url: URL)] {
        guard locations.bundleIdentifier != nil, isRealDirectory(locations.coreAICacheRoot) else { return [] }
        let builds = (try? FileManager.default.contentsOfDirectory(atPath: locations.coreAICacheRoot.path)) ?? []
        return builds.sorted().compactMap { build in
            guard isRealDirectory(locations.coreAICacheRoot.appending(path: build, directoryHint: .isDirectory)),
                  let url = locations.cacheDirectory(osBuild: build),
                  isRealDirectory(url) else { return nil }
            return (build, url)
        }
    }

    /// Allocated size of `url` and everything under it, following no symlinks
    /// (a symlink counts as itself; nothing it points to is measured).
    public static func allocatedSize(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        func size(_ values: URLResourceValues?) -> Int64 {
            Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        let rootValues = try? url.resourceValues(forKeys: keys)
        guard let rootValues else { return 0 }
        if rootValues.isSymbolicLink == true || rootValues.isRegularFile == true { return size(rootValues) }

        var total: Int64 = 0
        // The enumerator never descends into symlinked folders.
        guard let walker = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: []) else { return 0 }
        for case let file as URL in walker {
            let values = try? file.resourceValues(forKeys: keys)
            if values?.isRegularFile == true || values?.isSymbolicLink == true {
                total += size(values)
            }
        }
        return total
    }

    /// A directory that is not itself a symlink.
    static func isRealDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
            return false
        }
        return values.isDirectory == true && values.isSymbolicLink != true
    }
}

// MARK: - Delete guard

/// What the Storage page may delete: only this app's Core AI cache folders,
/// `<coreAICacheRoot>/<build>/<bundle id>`, checked on standardized and
/// symlink-resolved paths. Everything else is refused.
public enum StorageGuard {
    public enum Refusal: Error, Equatable, CustomStringConvertible {
        case outsideRoot(String)
        case notACacheFolder(String)

        public var description: String {
            switch self {
            case .outsideRoot(let path): return "Refused to delete \(path): it isn't in the model cache folder."
            case .notACacheFolder(let path): return "Refused to delete \(path): it isn't this app's model cache."
            }
        }
    }

    /// `name` is one ordinary path component: not empty, `.` or `..`, no `/`.
    public static func isPlainComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    /// `url` is strictly below `root` (never `root` itself), comparing whole
    /// path components of the standardized paths — `/a/bc` isn't under `/a/b`.
    public static func isStrictlyInside(_ url: URL, root: URL) -> Bool {
        let path = url.standardizedFileURL.pathComponents
        let base = root.standardizedFileURL.pathComponents
        return path.count > base.count && Array(path.prefix(base.count)) == base
    }

    /// Throws unless `url` is this app's cache folder for some macOS build:
    /// exactly `<coreAICacheRoot>/<build>/<bundle id>`, both after
    /// standardizing and after resolving symlinks in its parent folders (a
    /// symlinked build folder pointing elsewhere is refused).
    public static func validateCacheDeletion(_ url: URL, locations: StorageLocations) throws {
        let root = locations.coreAICacheRoot
        guard let bundleID = locations.bundleIdentifier, isPlainComponent(bundleID),
              isStrictlyInside(url, root: root) else {
            throw Refusal.outsideRoot(url.path)
        }
        let path = url.standardizedFileURL.pathComponents
        let relative = Array(path.dropFirst(root.standardizedFileURL.pathComponents.count))
        guard relative.count == 2, isPlainComponent(relative[0]), relative[1] == bundleID else {
            throw Refusal.notACacheFolder(url.path)
        }
        // The folder holding it must really be inside the root (resolving any
        // symlinks on the way); the folder itself may be a link (removing a
        // link never touches what it points to).
        let parent = url.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath()
        let resolvedRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        guard isStrictlyInside(parent, root: resolvedRoot),
              parent.pathComponents.count == resolvedRoot.pathComponents.count + 1 else {
            throw Refusal.outsideRoot(url.path)
        }
    }

    /// Delete the given cache folders, each checked by `validateCacheDeletion`
    /// first; nothing is deleted if any is refused. Missing folders are fine.
    /// Blocking: call off the main thread.
    public static func removeCaches(_ urls: [URL], locations: StorageLocations) throws {
        for url in urls { try validateCacheDeletion(url, locations: locations) }
        let fm = FileManager.default
        for url in urls {
            // `fileExists` follows links; a dangling link must go too.
            if (try? url.checkResourceIsReachable()) == true
                || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
                try fm.removeItem(at: url)
            }
        }
    }

    /// Delete this app's cache for every macOS build (current and older).
    /// Returns the folders removed.
    @discardableResult
    public static func removeAllCaches(_ locations: StorageLocations) throws -> [URL] {
        let urls = StorageScanner.cacheFolders(locations).map(\.url)
        try removeCaches(urls, locations: locations)
        return urls
    }

    /// Delete this app's caches for macOS builds other than the running one.
    @discardableResult
    public static func removeStaleCaches(_ locations: StorageLocations) throws -> [URL] {
        let urls = StorageScanner.cacheFolders(locations)
            .filter { $0.osBuild != locations.currentOSBuild }
            .map(\.url)
        try removeCaches(urls, locations: locations)
        return urls
    }
}
