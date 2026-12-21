// State behind the Storage page: the latest disk-usage report (measured off
// the main thread) and the two cache actions. Path discovery, sizing and the
// delete guard are `StorageLocations` / `StorageScanner` / `StorageGuard` in
// PrivoVoiceKit; this only schedules them and reloads the model around a
// cache clear.

import Foundation
import Observation
import PrivoVoiceKit

@MainActor
@Observable
final class StorageModel {
    enum Activity: Equatable {
        case idle
        /// Deleting the whole model cache, then preparing the model again.
        case clearingCache
        /// Deleting the caches of older macOS builds.
        case removingOldCaches
    }

    private(set) var report: StorageReport?
    private(set) var isScanning = false
    private(set) var activity: Activity = .idle
    /// The last action's failure, shown on the page until the next action.
    private(set) var lastError: String?
    /// The running macOS build, for the cache rows.
    var currentOSBuild: String? { locations().currentOSBuild }

    private let dictation: DictationController
    private let locations: @MainActor () -> StorageLocations
    private var scanGeneration = 0

    init(dictation: DictationController, locations: @escaping @MainActor () -> StorageLocations) {
        self.dictation = dictation
        self.locations = locations
    }

    /// Re-measure everything in the background. A newer refresh wins.
    func refresh() {
        scanGeneration += 1
        let generation = scanGeneration
        let locations = self.locations()
        isScanning = true
        Task {
            let report = await Task.detached(priority: .utility) {
                StorageScanner.scan(locations)
            }.value
            guard generation == scanGeneration else { return }
            self.report = report
            isScanning = false
        }
    }

    /// Delete this app's Core AI cache for every macOS build: the speech
    /// model is unloaded first (the sidecar stops), and the selected model is
    /// prepared again afterwards, showing "Warming up" meanwhile.
    func clearModelCache() {
        guard activity == .idle else { return }
        activity = .clearingCache
        lastError = nil
        let locations = self.locations()
        Task {
            do {
                let done = try await dictation.reloadModel {
                    try StorageGuard.removeAllCaches(locations)
                }
                if !done { lastError = "Finish the dictation in progress, then try again." }
            } catch {
                lastError = "\(error)"
            }
            activity = .idle
            refresh()
        }
    }

    /// Delete the caches left by older macOS builds. Nothing uses them, so
    /// the model stays loaded.
    func removeOldCaches() {
        guard activity == .idle else { return }
        activity = .removingOldCaches
        lastError = nil
        let locations = self.locations()
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try StorageGuard.removeStaleCaches(locations)
                }.value
            } catch {
                lastError = "\(error)"
            }
            activity = .idle
            refresh()
        }
    }
}
