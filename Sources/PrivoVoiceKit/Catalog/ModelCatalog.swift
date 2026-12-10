// The shipping model catalog — UI-agnostic metadata for every checkpoint PrivoVoice
// supports, mirroring the support matrix in the repo README. This is display +
// install metadata only; the runtime backend is still auto-detected from the
// `.aimodel` when a transcriber is built.

import Foundation
import VoixfulEngine

/// A qualitative 1–3 rating rendered as filled/empty pips in the UI.
public enum Rating: Int, Sendable, Comparable, Codable {
    case fair = 1, good = 2, excellent = 3

    public static func < (lhs: Rating, rhs: Rating) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .fair: return "Fair"
        case .good: return "Good"
        case .excellent: return "Excellent"
        }
    }
}

/// A language a model can transcribe, keyed by ISO-639 code so the Models page
/// can filter on it. `displayName` is localized for the current user.
public struct LanguageTag: Sendable, Hashable, Codable, Identifiable {
    public let code: String            // e.g. "en", "de", "fr"
    public var id: String { code }
    public init(_ code: String) { self.code = code }

    public var displayName: String {
        Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
    }
}

/// Where an installable asset can be fetched from. The `.aimodel` is a directory;
/// a Hugging Face repo is expected to mirror that directory's contents at its root.
public enum DownloadSource: Sendable, Hashable, Codable {
    case huggingFace(repo: String, revision: String)
}

/// Static, UI-agnostic description of one installable model checkpoint.
public struct ModelSpec: Identifiable, Sendable, Hashable {
    /// Stable slug (also the install directory basename, sans `.aimodel`).
    public let id: String
    public let displayName: String
    public let backend: ModelBackend
    /// Upstream checkpoint the weights derive from (attribution).
    public let upstreamRepo: String
    /// The on-disk `.aimodel` directory name once installed.
    public let assetName: String
    /// Directory names earlier PrivoVoice releases installed this model under
    /// (e.g. the `-palette4` builds before 0.6.0). The engine can't use them any
    /// more, so one of these on disk without `assetName` means the model needs
    /// an update: it is shown as such, never loaded, and removed once the new
    /// build is installed (or the model is deleted).
    public let legacyAssetNames: [String]
    public let parameters: String
    public let approxSizeMB: Int
    public let languages: [LanguageTag]
    /// Native streaming (words appear while you speak) vs. re-transcribe partials.
    public let streaming: Bool
    /// Live-mic responsiveness (how fast a refresh pass is).
    public let speed: Rating
    /// Transcription accuracy (inverse of leaderboard WER, bucketed).
    public let accuracy: Rating
    public let weightsLicense: String
    /// Open ASR Leaderboard mean WER for the source checkpoint (lower = better).
    public let werLeaderboard: Double?
    /// Longest audio (seconds) the model transcribes well in a single pass before
    /// it must be segmented. `nil` ⇒ effectively unbounded (a native streaming
    /// model). Drives the HUD's countdown "lens" and the segment reminders.
    public let maxAudioSeconds: Double?
    /// One-line "what it's best for".
    public let summary: String
    /// Where to auto-download from; `nil` ⇒ install by importing a local asset.
    public let download: DownloadSource?
    /// Day the upstream model was first published (`YYYY-MM-DD`, the creation
    /// date of `upstreamRepo` on Hugging Face) — not the date of our conversion.
    public let releaseDate: String?

    public init(
        id: String, displayName: String, backend: ModelBackend, upstreamRepo: String,
        assetName: String, legacyAssetNames: [String] = [], parameters: String, approxSizeMB: Int, languages: [LanguageTag],
        streaming: Bool, speed: Rating, accuracy: Rating, weightsLicense: String,
        werLeaderboard: Double?, maxAudioSeconds: Double?, summary: String,
        download: DownloadSource?, releaseDate: String? = nil
    ) {
        self.id = id; self.displayName = displayName; self.backend = backend
        self.upstreamRepo = upstreamRepo; self.assetName = assetName
        self.legacyAssetNames = legacyAssetNames
        self.parameters = parameters; self.approxSizeMB = approxSizeMB
        self.languages = languages; self.streaming = streaming; self.speed = speed
        self.accuracy = accuracy; self.weightsLicense = weightsLicense
        self.werLeaderboard = werLeaderboard; self.maxAudioSeconds = maxAudioSeconds
        self.summary = summary; self.download = download
        self.releaseDate = releaseDate
    }

    /// Longest audio this model transcribes in ONE pass (16 kHz seconds), sourced
    /// from the core `ModelBackend`. Beyond it the transcriber segments on silence
    /// automatically (Voixful `LongForm`), so this is an informational hint — e.g.
    /// a HUD countdown to the next re-transcribe boundary — NOT a dictation cap.
    /// `nil` for streaming backends (Nemotron), which have no window.
    public var singlePassWindowSeconds: Double? { backend.singlePassWindowSeconds }

    /// `releaseDate` as a `Date` (midnight UTC), or nil when absent/malformed.
    public var releaseDateValue: Date? {
        guard let releaseDate else { return nil }
        return try? Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().parse(releaseDate)
    }

    /// Month and year of the upstream release for display, e.g. "Dec 2026".
    public var releaseMonthText: String? {
        guard let date = releaseDateValue else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .omitted).month(.abbreviated).year()
        style.timeZone = .gmt
        return date.formatted(style)
    }
}

/// The 25 European locales Parakeet v3 covers (README: "European incl. …").
private let parakeetV3Languages: [LanguageTag] = [
    "en", "de", "fr", "es", "it", "pt", "pl", "uk", "ru", "nl", "cs", "sv", "da",
    "fi", "el", "hu", "ro", "bg", "hr", "sk", "sl", "lt", "lv", "et", "mt",
].map(LanguageTag.init)

/// The locales Nemotron 3.5 ASR transcribes out of the box (transcription-ready +
/// broad-coverage tiers; the 8 adaptation-ready locales are left out).
private let nemotron35Languages: [LanguageTag] = [
    "en", "es", "fr", "it", "pt", "nl", "de", "tr", "ru", "ar", "hi", "ja", "ko", "vi",
    "uk", "pl", "sv", "cs", "nb", "da", "bg", "fi", "hr", "sk", "zh", "hu", "ro", "et",
].map(LanguageTag.init)

/// A confident subset of Qwen3-ASR's 52 languages and dialects.
private let qwen3Languages: [LanguageTag] = [
    "en", "zh", "de", "fr", "es", "it", "pt", "ru", "ja", "ko", "ar", "nl", "tr", "pl",
    "id", "vi", "th", "hi",
].map(LanguageTag.init)

/// The 14 languages Cohere Transcribe 2 (Nano and 2.0) was trained on.
private let cohere2Languages: [LanguageTag] = [
    "ar", "de", "el", "en", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "vi", "zh",
].map(LanguageTag.init)

/// The catalog. Order = recommended default first (Nemotron: lowest-latency
/// dictation).
public enum ModelCatalog {
    /// Planned Hugging Face org the converted assets publish under. Until the
    /// assets are published, downloads surface a clear "not yet available"
    /// error and users install via Import.
    static let hfOrg = "AustinJiangH"

    public static let all: [ModelSpec] = [
        ModelSpec(
            id: "nemotron-speech-streaming-en-0.6b",
            displayName: "Nemotron Streaming",
            backend: .nemotron,
            upstreamRepo: "nvidia/nemotron-speech-streaming-en-0.6b",
            assetName: "nemotron-speech-streaming-en-0.6b-v2.aimodel",
            legacyAssetNames: ["nemotron-speech-streaming-en-0.6b-palette4.aimodel"],
            parameters: "0.6 B",
            approxSizeMB: 858,   // measured v2 .aimodel on disk (int8 encoder + NeMo mel and RNN-T sidecars)
            languages: [LanguageTag("en")],
            streaming: true,
            speed: .excellent,
            accuracy: .good,
            weightsLicense: "NVIDIA Open Model License",
            werLeaderboard: 5.73,
            maxAudioSeconds: nil,   // streaming: unbounded (caches across the utterance)
            summary: "Lowest-latency dictation — words appear while you speak.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-nemotron-speech-streaming-en-0.6b", revision: "main"),
            releaseDate: "2025-12-17"
        ),
        ModelSpec(
            id: "nemotron-3.5-asr-streaming-0.6b",
            displayName: "Nemotron 3.5 Multilingual",
            backend: .nemotron,
            upstreamRepo: "nvidia/nemotron-3.5-asr-streaming-0.6b",
            assetName: "nemotron-3.5-asr-streaming-0.6b-v2.aimodel",
            legacyAssetNames: ["nemotron-3.5-asr-streaming-0.6b-palette4.aimodel"],
            parameters: "0.6 B",
            approxSizeMB: 975,   // measured v2 .aimodel on disk (int8 encoder + NeMo mel and RNN-T sidecars)
            languages: nemotron35Languages,
            streaming: true,
            speed: .excellent,
            accuracy: .fair,   // not on the leaderboard; weaker than the English Nemotron on English
            weightsLicense: "OpenMDW-1.1",
            werLeaderboard: nil,
            maxAudioSeconds: nil,   // streaming: unbounded
            summary: "Streaming dictation in 28 languages — words appear while you speak. Use the English Nemotron for English.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-nemotron-3.5-asr-streaming-0.6b", revision: "main"),
            releaseDate: "2026-05-15"
        ),
        ModelSpec(
            id: "parakeet-tdt-0.6b-v2",
            displayName: "Parakeet TDT v2",
            backend: .parakeet,
            upstreamRepo: "nvidia/parakeet-tdt-0.6b-v2",
            assetName: "parakeet-tdt-0.6b-v2-v2.aimodel",
            legacyAssetNames: ["parakeet-tdt-0.6b-v2-palette4.aimodel"],
            parameters: "0.6 B",
            approxSizeMB: 786,   // measured v2 .aimodel on disk (int8 encoder + TDT sidecar)
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .excellent,
            accuracy: .good,
            weightsLicense: "CC-BY-4.0",
            werLeaderboard: 5.39,
            maxAudioSeconds: 1440,   // 24 min single pass, full attention (HF model card)
            summary: "Smallest footprint, fastest passes, best English accuracy of the small tier.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-parakeet-tdt-0.6b-v2", revision: "main"),
            releaseDate: "2025-04-15"
        ),
        ModelSpec(
            id: "parakeet-tdt-0.6b-v3",
            displayName: "Parakeet TDT v3",
            backend: .parakeet,
            upstreamRepo: "nvidia/parakeet-tdt-0.6b-v3",
            assetName: "parakeet-tdt-0.6b-v3-v2.aimodel",
            legacyAssetNames: ["parakeet-tdt-0.6b-v3-palette4.aimodel"],
            parameters: "0.6 B",
            approxSizeMB: 845,   // measured v2 .aimodel on disk (int8 encoder + TDT sidecar)
            languages: parakeetV3Languages,
            streaming: false,
            speed: .excellent,
            accuracy: .good,
            weightsLicense: "CC-BY-4.0",
            werLeaderboard: 5.66,
            maxAudioSeconds: 1440,   // 24 min default (HF card); ~3 h possible with local attention
            summary: "25 European languages, fast passes.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-parakeet-tdt-0.6b-v3", revision: "main"),
            releaseDate: "2025-08-04"
        ),
        ModelSpec(
            id: "granite-speech-4.1-2b-nar",
            displayName: "Granite Speech NAR",
            backend: .granite,
            upstreamRepo: "ibm-granite/granite-speech-4.1-2b-nar",
            assetName: "granite-speech-4.1-2b-nar-v2.aimodel",
            legacyAssetNames: ["granite-speech-4.1-2b-nar-palette4.aimodel"],
            parameters: "2.2 B",
            approxSizeMB: 2888,   // v2 .aimodel on disk (models.json convertedSizeMB)
            languages: ["en", "fr", "de", "es", "pt"].map(LanguageTag.init),
            streaming: false,
            speed: .good,
            accuracy: .excellent,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 4.95,
            maxAudioSeconds: 30,   // conservative: no official max; caller should chunk long audio
            summary: "Best accuracy we ship; strong live + file balance. No decode loop.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-granite-speech-4.1-2b-nar", revision: "main"),
            releaseDate: "2026-03-10"
        ),
        ModelSpec(
            id: "granite-speech-5.0-470m-turboctc",
            displayName: "Granite TurboCTC",
            backend: .turboctc,
            upstreamRepo: "ibm-granite/granite-speech-5.0-470m-turboctc",
            assetName: "granite-speech-5.0-470m-turboctc-v2.aimodel",
            legacyAssetNames: ["granite-speech-5.0-470m-turboctc-palette4.aimodel"],
            parameters: "0.47 B",
            approxSizeMB: 566,   // v2 .aimodel on disk (models.json convertedSizeMB)
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .excellent,
            accuracy: .excellent,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 5.00,
            maxAudioSeconds: 30,   // largest exported window (~30.7 s); longer audio is segmented
            summary: "Near-best accuracy at Parakeet size, with casing and punctuation; passes take ~10–20 ms.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-granite-speech-5.0-470m-turboctc", revision: "main"),
            releaseDate: "2026-08-04"
        ),
        // Cohere Transcribe (03-2026) is intentionally NOT listed: the upstream
        // checkpoint is access-gated by CohereLabs, so we don't redistribute it.
        // The engine backend still exists in the core for locally-imported
        // assets. Cohere Transcribe 2 (below) is ungated Apache-2.0 and ships.
        ModelSpec(
            id: "canary-qwen-2.5b",
            displayName: "Canary-Qwen",
            backend: .canary,
            upstreamRepo: "nvidia/canary-qwen-2.5b",
            assetName: "canary-qwen-2.5b-v2.aimodel",
            legacyAssetNames: ["canary-qwen-2.5b-palette4.aimodel"],
            parameters: "2.5 B",
            approxSizeMB: 3329,   // measured v2 .aimodel on disk; peak memory ~2.4 GB
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .fair,   // ~0.3 s per pass on a 10 s clip, ~0.5 s for 25.7 s (GPU)
            accuracy: .excellent,
            weightsLicense: "CC-BY-4.0",
            werLeaderboard: 5.06,
            maxAudioSeconds: 40,   // trained max 40 s; segment beyond that (HF model card)
            summary: "Best punctuation and casing we ship; passes take a few tenths of a second.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-canary-qwen-2.5b", revision: "main"),
            releaseDate: "2025-06-26"
        ),
        ModelSpec(
            id: "granite-speech-5.0-2b",
            displayName: "Granite Speech 5.0",
            backend: .granite5,
            upstreamRepo: "ibm-granite/granite-speech-5.0-2b",
            assetName: "granite-speech-5.0-2b-v2.aimodel",
            legacyAssetNames: ["granite-speech-5.0-2b-palette4.aimodel"],
            parameters: "2 B",
            approxSizeMB: 2707,   // measured v2 .aimodel on disk; peak memory ~0.82 GB
            languages: ["en", "fr", "de", "es", "pt", "ja"].map(LanguageTag.init),
            streaming: false,
            speed: .fair,   // ~0.33 s per pass on a 10 s clip, ~0.63 s for 25.7 s (GPU)
            accuracy: .excellent,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 5.06,
            maxAudioSeconds: 36,   // largest exported window; longer audio is segmented
            summary: "Punctuated, capitalized text in six languages with automatic language detection.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-granite-speech-5.0-2b", revision: "main"),
            releaseDate: "2026-10-07"
        ),
        ModelSpec(
            id: "qwen3-asr-0.6b",
            displayName: "Qwen3-ASR 0.6B",
            backend: .qwen3,
            upstreamRepo: "Qwen/Qwen3-ASR-0.6B",
            assetName: "qwen3-asr-0.6b-v2.aimodel",
            legacyAssetNames: ["qwen3-asr-0.6b-palette4.aimodel"],
            parameters: "0.6 B",
            approxSizeMB: 981,   // measured v2 .aimodel on disk; peak memory ~2.1 GB
            languages: qwen3Languages,
            streaming: false,
            speed: .good,   // ~0.12 s per pass on a 10 s clip, ~0.24 s for 25.7 s (GPU)
            accuracy: .good,   // no leaderboard WER for the 0.6B; rated one step below the 1.7B's bucket ceiling
            weightsLicense: "Apache-2.0",
            werLeaderboard: nil,
            maxAudioSeconds: 30,   // fixed 30 s audio window; longer audio is segmented
            summary: "Small, quick multilingual model (Chinese, Japanese, Korean and more).",
            download: .huggingFace(repo: "\(hfOrg)/voixful-qwen3-asr-0.6b", revision: "main"),
            releaseDate: "2026-01-28"
        ),
        ModelSpec(
            id: "qwen3-asr-1.7b",
            displayName: "Qwen3-ASR 1.7B",
            backend: .qwen3,
            upstreamRepo: "Qwen/Qwen3-ASR-1.7B",
            assetName: "qwen3-asr-1.7b-v2.aimodel",
            legacyAssetNames: ["qwen3-asr-1.7b-palette4.aimodel"],
            parameters: "1.7 B",
            approxSizeMB: 2438,   // measured v2 .aimodel on disk; peak memory ~2.2 GB
            languages: qwen3Languages,
            streaming: false,
            speed: .good,   // ~0.28 s per pass on a 10 s clip, ~0.5 s for 25.7 s (GPU)
            accuracy: .good,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 5.76,
            maxAudioSeconds: 30,   // fixed 30 s audio window; longer audio is segmented
            summary: "Accurate multilingual model (52 languages and dialects) with sub-second passes.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-qwen3-asr-1.7b", revision: "main"),
            releaseDate: "2026-01-28"
        ),
        ModelSpec(
            id: "cohere-transcribe-2.0-nano",
            displayName: "Cohere Transcribe 2 Nano",
            backend: .cohere2,
            upstreamRepo: "CohereLabs/cohere-transcribe-2.0-nano",
            assetName: "cohere-transcribe-2.0-nano-v2.aimodel",
            parameters: "0.45 B",
            approxSizeMB: 610,   // measured v2 .aimodel on disk; peak memory ~0.82 GB
            languages: cohere2Languages,
            streaming: false,
            speed: .good,   // ~56 ms per pass on a 10 s clip (GPU)
            accuracy: .good,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 5.77,
            maxAudioSeconds: 35,   // largest exported window; longer audio is segmented
            summary: "Small, quick and punctuated in 14 languages. Can detect the language on its own.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-cohere-transcribe-2.0-nano", revision: "main"),
            releaseDate: "2026-12-04"
        ),
        ModelSpec(
            id: "cohere-transcribe-2.0",
            displayName: "Cohere Transcribe 2",
            backend: .cohere2,
            upstreamRepo: "CohereLabs/cohere-transcribe-2.0",
            assetName: "cohere-transcribe-2.0-v2.aimodel",
            parameters: "2 B",
            approxSizeMB: 2438,   // measured v2 .aimodel on disk; peak memory ~2.75 GB
            languages: cohere2Languages,
            streaming: false,
            speed: .good,   // ~124 ms per pass on a 10 s clip (GPU)
            accuracy: .excellent,
            weightsLicense: "Apache-2.0",
            werLeaderboard: 4.97,
            maxAudioSeconds: 35,   // largest exported window; longer audio is segmented
            summary: "High accuracy in 14 languages, punctuated. Can detect the language on its own.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-cohere-transcribe-2.0", revision: "main"),
            releaseDate: "2026-12-04"
        ),
        // Whisper — the four middle-to-best checkpoints by WER. English-only here:
        // the engine's WhisperEngine.supportedLocales is en-US, and non-English is
        // unbenchmarked. All ship a hard 30 s single-pass window (segment beyond it).
        ModelSpec(
            id: "whisper-small",
            displayName: "Whisper Small",
            backend: .whisper,
            upstreamRepo: "openai/whisper-small",
            assetName: "whisper-small-v2.aimodel",
            legacyAssetNames: ["whisper-small-palette4.aimodel"],
            parameters: "0.24 B",
            approxSizeMB: 414,   // measured v2 .aimodel on disk; peak memory ~0.49 GB
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .excellent,   // ~0.06 s per pass on a 10 s clip (GPU)
            accuracy: .fair,
            weightsLicense: "MIT",
            werLeaderboard: 9.8,
            maxAudioSeconds: 30,   // Whisper's hard 30 s single-pass window
            summary: "Compact Whisper; solid English accuracy at a modest footprint.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-whisper-small", revision: "main"),
            releaseDate: "2022-09-26"
        ),
        ModelSpec(
            id: "whisper-medium",
            displayName: "Whisper Medium",
            backend: .whisper,
            upstreamRepo: "openai/whisper-medium",
            assetName: "whisper-medium-v2.aimodel",
            legacyAssetNames: ["whisper-medium-palette4.aimodel"],
            parameters: "0.77 B",
            approxSizeMB: 1198,   // measured v2 .aimodel on disk; peak memory ~0.88 GB
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .good,   // ~0.14 s per pass on a 10 s clip (GPU)
            accuracy: .fair,
            weightsLicense: "MIT",
            werLeaderboard: 8.6,
            maxAudioSeconds: 30,   // Whisper's hard 30 s single-pass window
            summary: "Larger Whisper; better English accuracy than Small.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-whisper-medium", revision: "main"),
            releaseDate: "2022-09-26"
        ),
        ModelSpec(
            id: "whisper-large-v3-turbo",
            displayName: "Whisper Large v3 Turbo",
            backend: .whisper,
            upstreamRepo: "openai/whisper-large-v3-turbo",
            assetName: "whisper-large-v3-turbo-v2.aimodel",
            legacyAssetNames: ["whisper-large-v3-turbo-palette4.aimodel"],
            parameters: "0.81 B",
            approxSizeMB: 1530,   // measured v2 .aimodel on disk
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .good,   // ~0.13 s per pass on a 10 s clip (GPU)
            accuracy: .fair,
            weightsLicense: "MIT",
            werLeaderboard: 7.83,
            maxAudioSeconds: 30,   // Whisper's hard 30 s single-pass window
            summary: "Near-large accuracy with a lighter, faster decoder.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-whisper-large-v3-turbo", revision: "main"),
            releaseDate: "2024-10-01"
        ),
        ModelSpec(
            id: "whisper-large-v3",
            displayName: "Whisper Large v3",
            backend: .whisper,
            upstreamRepo: "openai/whisper-large-v3",
            assetName: "whisper-large-v3-v2.aimodel",
            legacyAssetNames: ["whisper-large-v3-palette4.aimodel"],
            parameters: "1.55 B",
            approxSizeMB: 2357,   // measured v2 .aimodel on disk; peak memory ~1.42 GB
            languages: [LanguageTag("en")],
            streaming: false,
            speed: .good,   // ~0.26 s per pass on a 10 s clip (GPU)
            accuracy: .fair,
            weightsLicense: "MIT",
            werLeaderboard: 7.44,
            maxAudioSeconds: 30,   // Whisper's hard 30 s single-pass window
            summary: "Best Whisper English accuracy; the largest of the four.",
            download: .huggingFace(repo: "\(hfOrg)/voixful-whisper-large-v3", revision: "main"),
            releaseDate: "2023-11-07"
        ),
    ]

    /// Look up a spec by its stable id.
    public static func spec(id: String) -> ModelSpec? { all.first { $0.id == id } }

    /// Every distinct language across the catalog, sorted by display name — the
    /// source for the Models page language filter.
    public static var allLanguages: [LanguageTag] {
        let unique = Set(all.flatMap { $0.languages })
        return unique.sorted { $0.displayName < $1.displayName }
    }
}
