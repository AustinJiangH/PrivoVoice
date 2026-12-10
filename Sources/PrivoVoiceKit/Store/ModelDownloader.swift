// Fetches installable assets into the models directory.
//
// Two install paths:
//   • download(spec:)      — pull every file of the model's Hugging Face repo
//                            (the repo mirrors the `.aimodel` directory) into a
//                            staging dir, then atomically swap it into place.
//   • importLocal(_:from:) — copy an existing local `.aimodel` directory in.
//
// Per-model progress is observable so the Models page can show a bar. Progress
// is byte-level: while a file transfers, its received byte count is sampled
// (~10×/s) so the bar moves during the one huge `main.mlirb`, not just between
// files. Downloads are cancellable. `@MainActor` throughout; the network work is
// `await`ed so the main actor is never blocked.

import Foundation
import Observation
import Synchronization

/// Install progress for one model. Rendered by the model card.
public enum InstallState: Sendable, Equatable {
    case notInstalled
    case downloading(fraction: Double)   // 0…1, or <0 when total size is unknown
    case installing                      // moving staged files into place
    case installed
    case failed(String)
}

@MainActor
@Observable
public final class ModelDownloader {
    /// Live state per catalog id (absent ⇒ `.notInstalled`).
    public private(set) var states: [String: InstallState] = [:]

    private var tasks: [String: Task<Void, Never>] = [:]
    private let store: ModelStore
    private let settings: AppSettings
    private let session: URLSession
    private let progressInterval: Duration

    public convenience init(store: ModelStore, settings: AppSettings) {
        self.init(store: store, settings: settings, session: .shared)
    }

    /// `session` / `progressInterval` are injectable for tests (a stubbed
    /// `URLProtocol` session, a faster sampling rate).
    init(store: ModelStore, settings: AppSettings, session: URLSession,
         progressInterval: Duration = .milliseconds(100)) {
        self.store = store
        self.settings = settings
        self.session = session
        self.progressInterval = progressInterval
    }

    public func state(for spec: ModelSpec) -> InstallState {
        if store.isInstalled(spec) { return .installed }
        return states[spec.id] ?? .notInstalled
    }

    public func isBusy(_ spec: ModelSpec) -> Bool {
        switch states[spec.id] {
        case .downloading, .installing: return true
        default: return false
        }
    }

    public func cancel(_ spec: ModelSpec) {
        tasks[spec.id]?.cancel()
        tasks[spec.id] = nil
        states[spec.id] = .notInstalled
    }

    /// Kick off a download for `spec`. No-op if already installed or in flight.
    public func download(_ spec: ModelSpec) {
        guard !store.isInstalled(spec), tasks[spec.id] == nil else { return }
        guard let source = spec.download else {
            states[spec.id] = .failed("No download source — install by importing a local .aimodel.")
            return
        }
        states[spec.id] = .downloading(fraction: -1)
        let task = Task { @MainActor in
            // After cancel() the entry is already gone (and may belong to a
            // newer download), so a cancelled task leaves it alone.
            defer { if !Task.isCancelled { self.tasks[spec.id] = nil } }
            do {
                switch source {
                case let .huggingFace(repo, revision):
                    try await self.downloadHuggingFace(spec: spec, repo: repo, revision: revision)
                }
                self.states[spec.id] = .installed
                // The new build is in place: drop a superseded one (also refreshes).
                self.store.removeLegacyAssets(for: spec)
            } catch where Task.isCancelled || error is CancellationError {
                // cancel() already set .notInstalled. URLSession reports a
                // cancelled transfer as URLError(.cancelled), not
                // CancellationError — don't surface that as a failure.
                if !Task.isCancelled { self.states[spec.id] = .notInstalled }
            } catch {
                self.states[spec.id] = .failed(Self.friendly(error))
            }
        }
        tasks[spec.id] = task
    }

    /// Install by copying a local `.aimodel` directory into the models dir.
    public func importLocal(_ spec: ModelSpec, from source: URL) {
        guard tasks[spec.id] == nil else { return }
        states[spec.id] = .installing
        let task = Task { @MainActor in
            defer { self.tasks[spec.id] = nil }
            let dest = self.store.installURL(for: spec)
            let staging = self.settings.modelsDirectory
                .appending(path: spec.assetName + ".partial", directoryHint: .isDirectory)
            let fm = FileManager.default
            do {
                // Copy to a staging dir, then swap in — so a failed copy never
                // deletes the existing asset or leaves a half-copied "installed" one.
                try fm.createDirectory(at: self.settings.modelsDirectory, withIntermediateDirectories: true)
                if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
                try fm.copyItem(at: source, to: staging)
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.moveItem(at: staging, to: dest)
                self.states[spec.id] = .installed
                self.store.removeLegacyAssets(for: spec)   // also refreshes
            } catch {
                try? fm.removeItem(at: staging)   // don't litter on failure
                self.states[spec.id] = .failed(Self.friendly(error))
            }
        }
        tasks[spec.id] = task
    }

    // MARK: Hugging Face

    private struct TreeEntry: Decodable {
        let type: String
        let path: String
        let size: Int64?
    }

    /// A Hugging Face access token for gated/private repos: the Settings field,
    /// else the standard env vars (so `HF_TOKEN=… swift run` works too).
    private var hfToken: String? {
        if let t = settings.huggingFaceToken?.trimmingCharacters(in: .whitespacesAndNewlines),
           !t.isEmpty { return t }
        let env = ProcessInfo.processInfo.environment
        return env["HF_TOKEN"] ?? env["HUGGING_FACE_HUB_TOKEN"]
    }

    /// A request carrying the bearer token when we have one.
    private func authorized(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        if let token = hfToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func downloadHuggingFace(spec: ModelSpec, repo: String, revision: String) async throws {
        let fm = FileManager.default
        // 1. List the repo tree.
        let treeURL = URL(string:
            "https://huggingface.co/api/models/\(repo)/tree/\(revision)?recursive=true")!
        let (treeData, treeResp) = try await session.data(for: authorized(treeURL))
        guard let http = treeResp as? HTTPURLResponse else {
            throw DownloadError.message("No response from Hugging Face.")
        }
        if http.statusCode == 404 {
            throw DownloadError.message(
                "Not yet published on Hugging Face (\(repo)). Import a converted .aimodel instead.")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            // HF returns 401 for gated/private repos AND for repos that don't
            // exist (it masks not-found to avoid leaking existence), so cover both.
            throw DownloadError.message(hfToken == nil
                ? "\(repo) isn't accessible — it may be gated/private (add a Hugging Face "
                    + "token in Settings → Models, or set HF_TOKEN) or not yet published. "
                    + "You can Import a local .aimodel instead."
                : "Hugging Face rejected the request for \(repo) (HTTP \(http.statusCode)). "
                    + "Check the token is valid and has access, or that the repo exists.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DownloadError.message("Hugging Face returned HTTP \(http.statusCode).")
        }
        let entries = try JSONDecoder().decode([TreeEntry].self, from: treeData)
        let files = entries.filter { $0.type == "file" }
        guard !files.isEmpty else {
            throw DownloadError.message("Repo \(repo) has no files.")
        }
        let totalBytes = files.compactMap(\.size).reduce(0, +)

        // 2. Stage into a sibling temp dir, then swap into place atomically.
        let dest = store.installURL(for: spec)
        let staging = settings.modelsDirectory
            .appending(path: spec.assetName + ".partial", directoryHint: .isDirectory)
        try fm.createDirectory(at: settings.modelsDirectory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        // Remove the staging dir on cancel/failure (no-op after the success swap).
        defer { try? fm.removeItem(at: staging) }

        // Progress = (bytes of finished files + bytes received of the current
        // file) / tree total. Each file's contribution is capped at its listed
        // size (a server reporting a different length can't push the bar past
        // that file's share), and the published fraction never moves backwards.
        var downloaded: Int64 = 0
        var lastFraction = 0.0
        func publish(currentBytes: Int64) {
            guard totalBytes > 0 else {
                states[spec.id] = .downloading(fraction: -1)
                return
            }
            let fraction = min(1, Double(downloaded + currentBytes) / Double(totalBytes))
            guard fraction > lastFraction else { return }
            lastFraction = fraction
            states[spec.id] = .downloading(fraction: fraction)
        }

        for file in files {
            try Task.checkCancellation()
            let fileURL = URL(string:
                "https://huggingface.co/\(repo)/resolve/\(revision)/\(file.path)")!
            let cap = file.size ?? 0
            let (tmp, resp) = try await fetchFile(authorized(fileURL)) { received in
                publish(currentBytes: min(received, cap))
            }
            // Delete our copy of the temp file however this iteration ends.
            defer { try? fm.removeItem(at: tmp) }
            guard let fh = resp as? HTTPURLResponse, (200..<300).contains(fh.statusCode) else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                throw DownloadError.message(
                    code == 401 || code == 403
                        ? "Not authorized to download \(file.path) (HTTP \(code)) — the repo is gated; "
                            + "accept its terms on Hugging Face and use a token with access."
                        : "Failed to download \(file.path) (HTTP \(code)).")
            }
            let target = staging.appending(path: file.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: tmp, to: target)

            downloaded += cap
            publish(currentBytes: 0)
        }

        // 3. Swap staging → final.
        states[spec.id] = .installing
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: staging, to: dest)
    }

    /// Download one URL to a temp file, calling `onProgress` on the main actor
    /// with the bytes received so far — sampled every `progressInterval` while
    /// the transfer runs (the async `download(for:)` API doesn't deliver
    /// `didWriteData`, so the task's byte counter is polled instead). Redirects
    /// and auth behave exactly as with `session.download(for:)`; cancelling the
    /// calling task cancels the transfer.
    private func fetchFile(
        _ request: URLRequest,
        onProgress: @escaping @MainActor (Int64) -> Void
    ) async throws -> (URL, URLResponse) {
        let tracker = TaskTracker()
        let interval = progressInterval
        let sampler = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                if Task.isCancelled { break }
                if let received = tracker.bytesReceived, received > 0 { onProgress(received) }
            }
        }
        defer { sampler.cancel() }
        return try await session.download(for: request, delegate: tracker)
    }

    /// Per-task delegate that only captures the task the async API creates, so
    /// its byte counter can be sampled.
    private final class TaskTracker: NSObject, URLSessionTaskDelegate, Sendable {
        private let task = Mutex<URLSessionTask?>(nil)

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            self.task.withLock { $0 = task }
        }

        var bytesReceived: Int64? {
            task.withLock { $0?.countOfBytesReceived }
        }
    }

    private enum DownloadError: Error { case message(String) }

    private static func friendly(_ error: Error) -> String {
        if case DownloadError.message(let m) = error { return m }
        return (error as NSError).localizedDescription
    }
}
