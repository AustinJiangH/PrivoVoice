// swift-tools-version: 6.0
// PrivoVoice dictation app — a macOS push-to-talk dictation front-end built on the
// Voixful core API (the root package, referenced by local path).
//
// Two-process architecture (Handy-style, native): the UI process owns the menu
// bar, hotkey, mic, HUD, and paste; a separate resident engine process loads the
// Core AI model and transcribes, so a model-runtime crash can't take the UI down.
// They talk over a length-prefixed stdio protocol.
//
// Targets:
//   • PrivoVoiceKit           — reusable, UI-agnostic core (catalog, store, settings,
//                            DictationController + the DictationEngine protocol with
//                            an in-process impl). Portable to iOS.
//   • PrivoVoiceIPC           — the tiny wire protocol shared by both processes.
//   • PrivoVoiceApp           — the macOS SwiftUI UI process (spawns the engine).
//   • PrivoVoiceHelper  — the resident engine process (the sidecar).

import PackageDescription

let package = Package(
    name: "PrivoVoice",
    platforms: [
        .macOS("27.0"),
    ],
    products: [
        .library(name: "PrivoVoiceKit", targets: ["PrivoVoiceKit"]),
        .executable(name: "PrivoVoice", targets: ["PrivoVoiceApp"]),
        // Built as a product so it's always compiled; the UI process spawns it.
        .executable(name: "PrivoVoiceHelper", targets: ["PrivoVoiceHelper"]),
    ],
    dependencies: [
        // The Voixful engine — the open-source speech package this app dogfoods.
        // Pinned to a release tag; for lock-step engine development, override
        // with the sibling checkout: `swift package edit Voixful --path ../voixful`.
        // Pinned to an unreleased Voixful main commit (Cohere 2 v2 assets, resident
        // model API). Switch back to `from: "<version>"` when Voixful is next released.
        .package(url: "https://github.com/AustinJiangH/voixful.git", revision: "6fb41ddb13a1cdbfe068b09df719baa9bdc90856"),
        // MLX inference for the optional transcript-formatter LLM (MLXLLM/MLXLMCommon).
        // 3.x is the successor of mlx-swift-examples' LLM libraries; it no longer
        // bundles a tokenizer, so the formatter adapts swift-transformers' own
        // (see `TransformersTokenizerLoader`). Minor-pinned: 3.x minors may break.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", .upToNextMinor(from: "3.32.3")),
        // Hugging Face Hub downloads + tokenizers for the formatter model.
        .package(url: "https://github.com/huggingface/swift-transformers", .upToNextMinor(from: "1.3.5")),
    ],
    targets: [
        // MARK: Cross-process wire protocol (Foundation-only, both processes share)
        .target(name: "PrivoVoiceIPC"),

        // MARK: Reusable core (portable across macOS / iOS)
        .target(
            name: "PrivoVoiceKit",
            dependencies: [
                .product(name: "VoixfulSpeech", package: "Voixful"),
                .product(name: "VoixfulEngine", package: "Voixful"),
                .product(name: "VoixfulNemotronStreaming", package: "Voixful"),
                .product(name: "VoixfulParakeetTDT", package: "Voixful"),
                .product(name: "VoixfulCohereTranscribe", package: "Voixful"),
                .product(name: "VoixfulGraniteNAR", package: "Voixful"),
                .product(name: "VoixfulGraniteTurboCTC", package: "Voixful"),
                .product(name: "VoixfulCanaryQwen", package: "Voixful"),
                .product(name: "VoixfulWhisper", package: "Voixful"),
                .product(name: "VoixfulQwen3ASR", package: "Voixful"),
                .product(name: "VoixfulGraniteSpeech5", package: "Voixful"),
                .product(name: "VoixfulCohereTranscribe2", package: "Voixful"),
                .product(name: "VoixfulFullContext", package: "Voixful"),
                // Resident (warm, reusable) speech models: `loadResidentModel`.
                .product(name: "VoixfulKit", package: "Voixful"),
                // Optional final-transcript formatter (small on-device LLM).
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Hub", package: "swift-transformers"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]
        ),

        // MARK: Engine process (the sidecar) — loads the model, transcribes
        .executableTarget(
            name: "PrivoVoiceHelper",
            dependencies: ["PrivoVoiceKit", "PrivoVoiceIPC"]
        ),

        // MARK: macOS SwiftUI app (UI process)
        .executableTarget(
            name: "PrivoVoiceApp",
            dependencies: ["PrivoVoiceKit", "PrivoVoiceIPC"],
            // Brand assets (menu-bar template logo). `.copy` keeps the SVG
            // byte-for-byte; NSImage loads SVG natively on modern macOS.
            // Figtree (SIL OFL, licence alongside) is the heading font of the
            // window's Unsloth-style theme; see `Typeface`.
            resources: [
                .copy("Resources/MenuBarLogo.svg"),
                .copy("Resources/Fonts"),
            ],
            // Embed an Info.plist so macOS TCC grants REAL microphone audio (a
            // bare SwiftPM binary is otherwise fed silence) and the process runs
            // as a menu-bar accessory. Same linker trick the root CLI uses.
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/PrivoVoiceApp/Info.plist",
                ])
            ]
        ),

        // MARK: App UI tests — theme contrast checks + an opt-in offscreen
        // snapshot harness (`PRIVOVOICE_SNAPSHOT_DIR=… swift test --filter
        // PrivoVoiceAppTests`). Imports the app target; never starts the engine.
        .testTarget(
            name: "PrivoVoiceAppTests",
            dependencies: [
                "PrivoVoiceApp", "PrivoVoiceKit",
                .product(name: "VoixfulEngine", package: "Voixful"),
            ]
        ),

        // MARK: Kit unit tests (headless smoke coverage)
        .testTarget(
            name: "PrivoVoiceKitTests",
            dependencies: ["PrivoVoiceKit", "PrivoVoiceIPC"]
        ),
    ]
)
