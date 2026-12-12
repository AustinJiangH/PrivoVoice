// Byte-level download progress for `ModelDownloader`: the bar must move while a
// single large file transfers (not jump 0 → done), stay monotonic and ≤ 1, and
// cancel mid-file must stop the transfer and clean the staging dir. The network
// is stubbed with a `URLProtocol` that streams a body in timed chunks; it also
// redirects `resolve/` URLs to a fake CDN host like Hugging Face does.
//
// `testRealDownloadProgress` exercises the real network (gated by
// PRIVOVOICE_DOWNLOAD_SMOKE=1) into a temp dir and deletes it afterwards.

import XCTest
import Foundation
@testable import PrivoVoiceKit

// MARK: - Stub network

private struct StubRoute: Sendable {
    var status = 200
    var body = Data()
    var chunks = 1
    var chunkDelay: TimeInterval = 0
    /// Content-Length to advertise; nil ⇒ body.count.
    var advertisedLength: Int? = nil
    var redirectTo: String? = nil
}

private final class StubLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _stopped: [String] = []
    private var _chunksSent = 0
    func stopped(_ path: String) { lock.withLock { _stopped.append(path) } }
    func sentChunk() { lock.withLock { _chunksSent += 1 } }
    var stoppedPaths: [String] { lock.withLock { _stopped } }
    var chunksSent: Int { lock.withLock { _chunksSent } }
}

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: StubRoute] = [:]   // key: host + path
    nonisolated(unsafe) static var log = StubLog()

    private let lock = NSLock()
    private var cancelled = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let key = (url.host ?? "") + url.path
        guard let route = Self.routes[key] else {
            respond(status: 404, length: 0)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        if let target = route.redirectTo {
            let resp = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                                       headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!),
                                redirectResponse: resp)
            return
        }
        respond(status: route.status, length: route.advertisedLength ?? route.body.count)
        let n = max(1, route.chunks)
        let size = (route.body.count + n - 1) / max(n, 1)
        let pieces: [Data] = stride(from: 0, to: route.body.count, by: max(size, 1)).map {
            route.body.subdata(in: $0..<min($0 + size, route.body.count))
        }
        send(pieces[...], delay: route.chunkDelay)
    }

    private func respond(status: Int, length: Int) {
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Length": "\(length)"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
    }

    private func send(_ rest: ArraySlice<Data>, delay: TimeInterval) {
        if lock.withLock({ cancelled }) { return }
        guard let next = rest.first else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didLoad: next)
        Self.log.sentChunk()
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
            self.send(rest.dropFirst(), delay: delay)
        }
    }

    override func stopLoading() {
        lock.withLock { cancelled = true }
        Self.log.stopped(request.url?.path ?? "")
    }
}

// MARK: - Tests

final class ModelDownloaderProgressTests: XCTestCase {
    private let repo = "acme/fake-model"

    private func tempURL(_ suffix: String) -> URL {
        URL(fileURLWithPath: scratchDirectory("download").path + suffix)
    }

    /// CFNetwork leaves the partial file of a cancelled download task in the
    /// system temp folder (`CFNetworkDownload_*.tmp`; it does so for stubbed and
    /// real transfers alike, and no API hands out its path). When the test ends,
    /// remove the one this test caused: a file that appeared after this call and
    /// holds nothing but the stub's `byte`. Nothing else is touched.
    private func removeCancelledTransferFile(filledWith byte: UInt8) {
        let fm = FileManager.default
        let temp = TestScratch.root.deletingLastPathComponent()
        func transferFiles() -> Set<String> {
            Set(((try? fm.contentsOfDirectory(atPath: temp.path)) ?? [])
                .filter { $0.hasPrefix("CFNetworkDownload_") && $0.hasSuffix(".tmp") })
        }
        let before = transferFiles()
        addTeardownBlock {
            for name in transferFiles().subtracting(before) {
                let url = temp.appending(path: name)
                guard let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= 2_000_000,
                      data.allSatisfy({ $0 == byte }) else { continue }
                try? fm.removeItem(at: url)
            }
        }
    }

    private func fakeSpec(id: String, legacy: [String] = []) -> ModelSpec {
        ModelSpec(
            id: id, displayName: "Fake", backend: .parakeet, upstreamRepo: "x/y",
            assetName: "\(id)-v2.aimodel", legacyAssetNames: legacy,
            parameters: "0.6 B", approxSizeMB: 10,
            languages: [LanguageTag("en")], streaming: false, speed: .good, accuracy: .good,
            weightsLicense: "MIT", werLeaderboard: nil, maxAudioSeconds: nil, summary: "",
            download: .huggingFace(repo: repo, revision: "main"))
    }

    /// Routes for a repo of one tiny file + one large file whose `resolve/` URL
    /// redirects to a fake CDN that streams it in chunks.
    private func installRoutes(big: Data, listedBigSize: Int, chunks: Int, delay: TimeInterval,
                               advertised: Int? = nil) {
        let small = Data("{\"k\":1}".utf8)
        let tree = """
        [{"type":"file","path":"metadata.json","size":\(small.count)},
         {"type":"directory","path":"weights"},
         {"type":"file","path":"weights/main.mlirb","size":\(listedBigSize)}]
        """
        StubProtocol.log = StubLog()
        StubProtocol.routes = [
            "huggingface.co/api/models/\(repo)/tree/main": StubRoute(body: Data(tree.utf8)),
            "huggingface.co/\(repo)/resolve/main/metadata.json": StubRoute(body: small),
            "huggingface.co/\(repo)/resolve/main/weights/main.mlirb":
                StubRoute(redirectTo: "https://cdn.example.test/blob/main.mlirb"),
            "cdn.example.test/blob/main.mlirb":
                StubRoute(body: big, chunks: chunks, chunkDelay: delay, advertisedLength: advertised),
        ]
    }

    @MainActor
    private func makeDownloader() -> (ModelDownloader, ModelStore, URL) {
        let settings = AppSettings(storeURL: tempURL("/s.json"))
        let models = tempURL("/models")
        settings.modelsDirectory = models
        let store = ModelStore(settings: settings)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let downloader = ModelDownloader(store: store, settings: settings,
                                         session: URLSession(configuration: config),
                                         progressInterval: .milliseconds(20))
        return (downloader, store, models)
    }

    /// Poll the observable state until `done` holds, recording every distinct
    /// `.downloading` fraction seen.
    @MainActor
    private func record(_ downloader: ModelDownloader, _ spec: ModelSpec, timeout: TimeInterval = 15,
                        until done: (InstallState) -> Bool) async -> [Double] {
        var seen: [Double] = []
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let state = downloader.state(for: spec)
            if case .downloading(let f) = state, seen.last != f { seen.append(f) }
            if done(state) { break }
            if Date() > deadline { XCTFail("timed out in state \(state)"); break }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return seen
    }

    private func assertSane(_ fractions: [Double], file: StaticString = #filePath, line: UInt = #line) {
        let determinate = fractions.filter { $0 >= 0 }
        XCTAssertEqual(determinate, determinate.sorted(), "progress went backwards: \(fractions)",
                       file: file, line: line)
        XCTAssertTrue(determinate.allSatisfy { $0 <= 1 }, "fraction > 1: \(fractions)", file: file, line: line)
    }

    @MainActor
    func testProgressMovesDuringSingleLargeFile() async throws {
        let big = Data(repeating: 0xAB, count: 2_000_000)
        installRoutes(big: big, listedBigSize: big.count, chunks: 40, delay: 0.02)
        let (downloader, store, models) = makeDownloader()
        let spec = fakeSpec(id: "progress")

        downloader.download(spec)
        let seen = await record(downloader, spec) {
            if case .installed = $0 { return true }
            if case .failed = $0 { return true }
            return false
        }
        guard case .installed = downloader.state(for: spec) else {
            return XCTFail("expected .installed, got \(downloader.state(for: spec))")
        }
        assertSane(seen)
        // Several distinct values strictly inside (0, 1) while main.mlirb streamed.
        let intermediate = seen.filter { $0 > 0.01 && $0 < 0.99 }
        XCTAssertGreaterThanOrEqual(intermediate.count, 3, "no mid-file progress: \(seen)")
        let installed = store.installURL(for: spec).appending(path: "weights/main.mlirb")
        XCTAssertEqual(try Data(contentsOf: installed), big)
    }

    @MainActor
    func testCancelMidFileStopsTransferAndCleansStaging() async throws {
        // 200 chunks × 50 ms ≈ 10 s if not cancelled.
        let big = Data(repeating: 0xCD, count: 2_000_000)
        installRoutes(big: big, listedBigSize: big.count, chunks: 200, delay: 0.05)
        let (downloader, store, models) = makeDownloader()
        let spec = fakeSpec(id: "cancel")
        removeCancelledTransferFile(filledWith: 0xCD)

        downloader.download(spec)
        let seen = await record(downloader, spec) {
            if case .downloading(let f) = $0 { return f > 0.05 }
            return $0 != .notInstalled
        }
        guard case .downloading = downloader.state(for: spec) else {
            return XCTFail("expected mid-download, got \(downloader.state(for: spec)); seen \(seen)")
        }
        let cancelledAt = Date()
        downloader.cancel(spec)
        XCTAssertEqual(downloader.state(for: spec), .notInstalled)

        // The stub sees the transfer stopped promptly, and the staging dir goes away.
        let staging = models.appending(path: spec.assetName + ".partial")
        let deadline = Date().addingTimeInterval(3)
        while (StubProtocol.log.stoppedPaths.isEmpty
               || FileManager.default.fileExists(atPath: staging.path)) && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(StubProtocol.log.stoppedPaths.contains("/blob/main.mlirb"),
                      "transfer not stopped: \(StubProtocol.log.stoppedPaths)")
        XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path), "staging dir left behind")
        XCTAssertFalse(store.isInstalled(spec))
        let sentAtCancel = StubProtocol.log.chunksSent
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertLessThanOrEqual(StubProtocol.log.chunksSent - sentAtCancel, 1, "kept streaming after cancel")
        // A late progress sample must not resurrect the bar.
        XCTAssertEqual(downloader.state(for: spec), .notInstalled)
        XCTAssertFalse(downloader.isBusy(spec))
    }

    @MainActor
    func testServerLengthDifferentFromTreeStillInstallsAndStaysInRange() async throws {
        // Tree lists 500 KB but the CDN sends (and advertises) 1.5 MB.
        let big = Data(repeating: 0xEF, count: 1_500_000)
        installRoutes(big: big, listedBigSize: 500_000, chunks: 30, delay: 0.01)
        let (downloader, _, models) = makeDownloader()
        let spec = fakeSpec(id: "mismatch")

        downloader.download(spec)
        let seen = await record(downloader, spec) {
            if case .installed = $0 { return true }
            if case .failed = $0 { return true }
            return false
        }
        XCTAssertEqual(downloader.state(for: spec), .installed)
        assertSane(seen)
    }

    /// Installing the new build removes the superseded one an earlier release
    /// left in the models directory.
    @MainActor
    func testDownloadRemovesLegacyBuild() async throws {
        let big = Data(repeating: 0x5A, count: 100_000)
        installRoutes(big: big, listedBigSize: big.count, chunks: 2, delay: 0)
        let (downloader, store, models) = makeDownloader()
        let spec = fakeSpec(id: "upgrade", legacy: ["upgrade-palette4.aimodel"])
        let legacy = models.appending(path: "upgrade-palette4.aimodel", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appending(path: "main.mlirb"))

        downloader.download(spec)
        _ = await record(downloader, spec) {
            if case .installed = $0 { return true }
            if case .failed = $0 { return true }
            return false
        }
        XCTAssertEqual(downloader.state(for: spec), .installed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path), "legacy build left behind")
        let installed = store.installURL(for: spec).appending(path: "weights/main.mlirb")
        XCTAssertEqual(try Data(contentsOf: installed), big)
    }

    @MainActor
    func testHTTPErrorOnFileStillReportsMessage() async throws {
        installRoutes(big: Data(count: 10), listedBigSize: 10, chunks: 1, delay: 0)
        StubProtocol.routes["cdn.example.test/blob/main.mlirb"] = StubRoute(status: 403)
        let (downloader, _, models) = makeDownloader()
        let spec = fakeSpec(id: "forbidden")

        downloader.download(spec)
        _ = await record(downloader, spec) {
            if case .failed = $0 { return true }
            if case .installed = $0 { return true }
            return false
        }
        guard case .failed(let message) = downloader.state(for: spec) else {
            return XCTFail("expected .failed, got \(downloader.state(for: spec))")
        }
        XCTAssertTrue(message.contains("Not authorized to download weights/main.mlirb (HTTP 403)"), message)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: models.appending(path: spec.assetName + ".partial").path))
    }

    /// Real network, gated: downloads the public Cohere Transcribe 2 Nano repo
    /// (~430 MB) into a temp models dir, prints the progress sequence, deletes it.
    @MainActor
    func testRealDownloadProgress() async throws {
        guard ProcessInfo.processInfo.environment["PRIVOVOICE_DOWNLOAD_SMOKE"] == "1" else {
            throw XCTSkip("Set PRIVOVOICE_DOWNLOAD_SMOKE=1 to download a real model into a temp dir.")
        }
        let spec = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0-nano"))
        let settings = AppSettings(storeURL: tempURL("/s.json"))
        let models = tempURL("/models")
        settings.modelsDirectory = models
        let store = ModelStore(settings: settings)
        let downloader = ModelDownloader(store: store, settings: settings)

        let start = Date()
        downloader.download(spec)
        var samples: [(TimeInterval, Double)] = []
        let deadline = Date().addingTimeInterval(1800)
        while Date() < deadline {
            let state = downloader.state(for: spec)
            if case .downloading(let f) = state, samples.last?.1 != f {
                samples.append((Date().timeIntervalSince(start), f))
            }
            if case .installed = state { break }
            if case .failed(let m) = state { return XCTFail(m) }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(downloader.state(for: spec), .installed)
        let fractions = samples.map(\.1)
        assertSane(fractions)
        print("[download-smoke] \(samples.count) distinct fractions over \(String(format: "%.1f", elapsed)) s")
        let step = max(1, samples.count / 25)
        for (i, s) in samples.enumerated() where i % step == 0 || i == samples.count - 1 {
            print(String(format: "[download-smoke] t=%6.2fs  %.4f", s.0, s.1))
        }
        XCTAssertGreaterThan(fractions.filter { $0 > 0.01 && $0 < 0.99 }.count, 10)
    }
}
