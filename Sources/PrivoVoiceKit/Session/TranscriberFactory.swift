// Builds the right `Transcribing` module for a model, configured for live
// (push-to-talk) dictation. This is the app-side mirror of the CLI's `mic`
// switch: Nemotron streams natively; every full-context backend gets live
// partials via `LiveFullContextTranscriber`.

import Foundation
import VoixfulSpeech
import VoixfulEngine
import VoixfulNemotronStreaming
import VoixfulParakeetTDT
import VoixfulCohereTranscribe
import VoixfulGraniteNAR
import VoixfulGraniteTurboCTC
import VoixfulCanaryQwen
import VoixfulWhisper
import VoixfulQwen3ASR
import VoixfulGraniteSpeech5
import VoixfulCohereTranscribe2
import VoixfulFullContext

public enum TranscriberFactory {
    /// The backend an asset actually needs — detected from the asset itself
    /// (same as the CLI `mic` path), so an imported or mislabeled `.aimodel`
    /// loads the right runtime; the catalog's declared backend only when the
    /// on-disk summary can't be read.
    public static func resolvedBackend(modelURL: URL, declared: ModelBackend) -> ModelBackend {
        (try? ModelBackend.detect(modelURL: modelURL)) ?? declared
    }

    /// Full-context backends are kept resident across utterances (one warm
    /// engine vending a live transcriber per dictation, via Voixful's
    /// `loadResidentModel`). Nemotron streams through its own per-utterance
    /// transcriber (`makeLive`).
    public static func usesResidency(_ backend: ModelBackend) -> Bool {
        backend != .nemotron
    }

    /// Construct a live-dictation transcriber for an installed `.aimodel`.
    ///
    /// - Parameters:
    ///   - modelURL: the installed `.aimodel` directory.
    ///   - backend: the model's backend (from the catalog; the engine still
    ///     validates against the asset on load).
    ///   - locale: BCP-47 locale to request, or `Locale.autoDetect` for a model
    ///     that can detect the language itself.
    ///   - declaredBackend: the catalog's backend for this spec, used only as a
    ///     fallback if the asset can't be inspected.
    public static func makeLive(
        modelURL: URL, backend declaredBackend: ModelBackend, locale: Locale
    ) throws -> any Transcribing {
        // Detect the backend from the asset itself — same as the CLI `mic` path
        // (`ModelBackend.detect`) — so an imported or mislabeled `.aimodel` loads
        // the runtime it actually needs instead of failing opaquely against the
        // catalog's declared backend. Fall back to the declared backend only if
        // the on-disk summary can't be read.
        let backend = resolvedBackend(modelURL: modelURL, declared: declaredBackend)

        // Full-context backends read a sibling `pieces.txt` bundled in the asset.
        let pieces = modelURL.appending(path: "pieces.txt")
        switch backend {
        case .nemotron:
            return try NemotronStreamingTranscriber(
                modelURL: modelURL, locale: locale, chunkSizeMS: 320,
                mode: .streaming, reportingOptions: [.volatileResults], attributeOptions: [])
        case .parakeet:
            return LiveFullContextTranscriber<ParakeetTDTEngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .cohere:
            return LiveFullContextTranscriber<CohereTranscribeEngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .granite:
            return LiveFullContextTranscriber<GraniteNAREngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .turboctc:
            return LiveFullContextTranscriber<TurboCTCEngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .canary:
            return LiveFullContextTranscriber<CanaryQwenEngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .whisper:
            return LiveFullContextTranscriber<WhisperEngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .qwen3:
            // Qwen3-ASR bundles its own tokens.json; the pieces path is unused.
            return LiveFullContextTranscriber<Qwen3ASREngine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .granite5:
            return LiveFullContextTranscriber<Granite5Engine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        case .cohere2:
            // Self-contained asset (cohere2.json + tokens.json); the pieces path
            // is unused. The locale picks the decoder's language token on every
            // pass; `Locale.autoDetect` lets the model detect the language.
            return LiveFullContextTranscriber<Cohere2Engine>(
                modelURL: modelURL, piecesURL: pieces, locale: locale)
        }
    }
}
