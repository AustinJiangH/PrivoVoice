<div align="center">

<img src="docs/assets/logo.svg" alt="PrivoVoice logo — a bird over a shield" width="96" height="96">

# PrivoVoice

### You talk. We write.

**Hold your favorite key · speak · release** — it's typed wherever your cursor is.
…and your privacy is guaranteed: every word is transcribed on your Mac, never in the cloud.

**[🌐 Website](https://privovoice.com/)** · **[⬇️ Download](https://github.com/AustinJiangH/PrivoVoice/releases/latest)**

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Platform: macOS 27+](https://img.shields.io/badge/macOS-27%2B-black?logo=apple&logoColor=white)](#-quick-start)
[![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-required-black?logo=apple&logoColor=white)](#-quick-start)
[![Price: free](https://img.shields.io/badge/price-%240_forever-4c9a6b)](#-why-privovoice)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](#)
[![Engine: Voixful](https://img.shields.io/badge/engine-Voixful-4c9a6b)](https://github.com/AustinJiangH/voixful)
[![On-device](https://img.shields.io/badge/100%25-on--device-4c9a6b)](#-why-privovoice)

</div>

---

PrivoVoice turns **any** text field into a microphone. Hold your favorite key,
talk while a floating HUD shows your words live, release — the transcript lands
at your cursor, in whatever app you're using: email, docs, chat, code. Everything
runs **100% on-device** on Apple Silicon through Apple's Core AI runtime, powered
by the [**Voixful**](https://github.com/AustinJiangH/voixful) speech engine.
No cloud. No account. No subscription. Not "free trial", not "free tier" — just free.

```mermaid
flowchart LR
    A["⌥ Hold your key"] --> B["🎤 Speak"] --> C["⌥ Release"] --> D["⌨️ Typed at your cursor"]
```

*Nothing leaves your Mac — capture, transcription, polish, and paste all happen on-device.*

<div align="center">

<img src="docs/assets/hero-demo.gif" alt="PrivoVoice live-transcribing into Apple Notes while the hotkey is held" width="720">

*Live: hold the key, watch the HUD transcribe, release — the text lands in Notes.*

</div>

## ✨ Why PrivoVoice

- 🔒 **Truly private** — audio and text are processed locally and never leave the device. No network calls, no telemetry, no analytics. Works with Wi-Fi off.
- ⌨️ **Works everywhere** — pastes into any app at the cursor; no per-app integration.
- ␣ **Spacing that fits** — adds a space only when the text before the cursor needs one, and never next to Chinese or Japanese.
- ⚡ **Push-to-talk** — hold to talk, release to type. Your trigger key is *consumed*, so it never types while you dictate.
- 📺 **Live HUD** — a floating heads-up display shows the transcription *while* you speak.
- 🧠 **Your choice of model** — sixteen on-device models from 0.24 B to 2.5 B (best punctuation), covering 25+ languages. Pick the language you speak, or let Cohere Transcribe 2 and Nemotron 3.5 detect it. Download in-app; the Models tab organizes them by use case.
- ✍️ **Optional auto-polish** — an on-device LLM (Qwen3 1.7B, MLX 4-bit, ~1 GB opt-in download) fixes punctuation and mis-hearings, strips filler words, applies spoken self-corrections ("Monday — no wait, Tuesday" keeps only Tuesday), and formats spoken enumerations as numbered lists. Each behavior is its own toggle, all **off by default**; adds ~0.1–0.35 s per dictation once warm.
- 📊 **Dashboard** — minutes spoken, words typed, playful equivalents ("2.3× a sitcom episode"), and charts by day, hour, and model. Computed and stored locally, like everything else.
- 💾 **Storage page** — see what PrivoVoice keeps on disk (models, the formatter, Core AI's compiled-model cache, your dictation history) and clear the model cache or caches left by older macOS versions in one click.
- 🚀 **Guided onboarding** — pick what you'll use it for, get a model recommendation, choose your talk key, grant permissions. Dictating in minutes.
- 🛡️ **Minimal permissions** — Microphone + Accessibility only. **No Input Monitoring, ever.**
- 🧩 **Crash-isolated** — the model runs in a separate process, so an engine hiccup can't take the app down.
- 🆓 **Free & open source** — Apache-2.0, no account, no paywall, no usage limits.

## 🧠 Models

Pick a model in the **Models** tab and it downloads on-device. All are
compressed Apple Core AI conversions, published on Hugging Face; each card in
the app shows speed, accuracy, size, and language support at a glance:

| Model | Languages | Params · size | Weights | Best for |
| --- | --- | --- | --- | --- |
| [Nemotron Streaming](https://huggingface.co/AustinJiangH/voixful-nemotron-speech-streaming-en-0.6b) | English | 0.6 B · ~860 MB | NVIDIA Open Model | Lowest latency — *streams natively*, words appear while you speak |
| [Nemotron 3.5 Multilingual](https://huggingface.co/AustinJiangH/voixful-nemotron-3.5-asr-streaming-0.6b) | 28 languages · auto-detect | 0.6 B · ~980 MB | OpenMDW-1.1 | Streaming dictation beyond English |
| [Parakeet TDT v2](https://huggingface.co/AustinJiangH/voixful-parakeet-tdt-0.6b-v2) | English | 0.6 B · ~790 MB | CC-BY-4.0 | Among the fastest, best English accuracy of the small tier |
| [Parakeet TDT v3](https://huggingface.co/AustinJiangH/voixful-parakeet-tdt-0.6b-v3) | 25 European languages | 0.6 B · ~850 MB | CC-BY-4.0 | Multilingual, still fast |
| [Granite Speech NAR](https://huggingface.co/AustinJiangH/voixful-granite-speech-4.1-2b-nar) | en · fr · de · es · pt | 2.2 B · ~2.9 GB | Apache-2.0 | The most accurate overall |
| [Granite TurboCTC](https://huggingface.co/AustinJiangH/voixful-granite-speech-5.0-470m-turboctc) | English | 0.47 B · ~570 MB | Apache-2.0 | Near-best accuracy at Parakeet size and speed, cased and punctuated |
| [Canary-Qwen](https://huggingface.co/AustinJiangH/voixful-canary-qwen-2.5b) | English | 2.5 B · ~3.3 GB | CC-BY-4.0 | Best punctuation and casing (~2.4 GB memory in use) |
| [Granite Speech 5.0](https://huggingface.co/AustinJiangH/voixful-granite-speech-5.0-2b) | en · fr · de · es · pt · ja | 2 B · ~2.7 GB | Apache-2.0 | Punctuated text in six languages, detects which one on its own |
| [Qwen3-ASR 0.6B](https://huggingface.co/AustinJiangH/voixful-qwen3-asr-0.6b) | 18 languages incl. zh · ja · ko | 0.6 B · ~980 MB | Apache-2.0 | Small, quick multilingual model |
| [Qwen3-ASR 1.7B](https://huggingface.co/AustinJiangH/voixful-qwen3-asr-1.7b) | 18 languages incl. zh · ja · ko | 1.7 B · ~2.4 GB | Apache-2.0 | More accurate multilingual, still sub-second passes |
| [Cohere Transcribe 2 Nano](https://huggingface.co/AustinJiangH/voixful-cohere-transcribe-2.0-nano) | 14 languages · auto-detect | 0.45 B · ~610 MB | Apache-2.0 | Small, quick and punctuated in 14 languages (~0.9 GB memory in use) |
| [Cohere Transcribe 2](https://huggingface.co/AustinJiangH/voixful-cohere-transcribe-2.0) | 14 languages · auto-detect | 2 B · ~2.4 GB | Apache-2.0 | High accuracy in 14 languages (~2.8 GB memory in use) |
| [Whisper Small](https://huggingface.co/AustinJiangH/voixful-whisper-small) | English | 0.24 B · ~410 MB | MIT | Compact Whisper at a modest footprint |
| [Whisper Medium](https://huggingface.co/AustinJiangH/voixful-whisper-medium) | English | 0.77 B · ~1.2 GB | MIT | Better English accuracy than Small |
| [Whisper Large v3 Turbo](https://huggingface.co/AustinJiangH/voixful-whisper-large-v3-turbo) | English | 0.81 B · ~1.5 GB | MIT | Near-large accuracy with a lighter, faster decoder |
| [Whisper Large v3](https://huggingface.co/AustinJiangH/voixful-whisper-large-v3) | English | 1.55 B · ~2.4 GB | MIT | Best Whisper English accuracy |

> Only Nemotron streams natively; the others re-transcribe the growing utterance
> for live partials. Whisper models have a hard 30 s single-pass window — longer
> dictations are segmented automatically on silence.

**Language.** Most models need no setting: they are English-only or work out
the language themselves. Nemotron 3.5 Multilingual and Cohere Transcribe 2 do
better when told what to expect, so for them **Settings → Dictation →
Language** (also on the model's card once it's in use) lets you pick a
language or **Auto-detect**. The default is a specific language (English).
Auto-detect works best when you stay in one language for a while; quick
switches and very short phrases can be misheard. Cohere Transcribe 2 covers
Arabic, Chinese, Dutch, English, French, German, Greek, Italian, Japanese,
Korean, Polish, Portuguese, Spanish and Vietnamese.

## 📦 Install

```bash
brew install --cask austinjiangh/tap/privovoice
```

> **Tip:** add `--no-quarantine` to skip macOS's first-open Gatekeeper prompt —
> the app is open source but not yet notarized by Apple.

Or download the DMG from [Releases](https://github.com/AustinJiangH/PrivoVoice/releases/latest),
drag **PrivoVoice** to Applications, then right-click → **Open** the first time —
or unblock it once from the terminal:

```bash
xattr -d com.apple.quarantine /Applications/PrivoVoice.app
```

Either way, onboarding greets you on first launch.

## 🚀 Quick start

> PrivoVoice is built on the [Voixful](https://github.com/AustinJiangH/voixful) speech
> engine, fetched automatically as a pinned SwiftPM dependency — no extra setup.
> (Hacking on the engine itself? `swift package edit Voixful --path ../voixful`
> points the build at a local checkout.)

```bash
git clone https://github.com/AustinJiangH/PrivoVoice.git
cd PrivoVoice
```

Run it:

```bash
swift run PrivoVoice          # dev run (menu-bar app)
```

Or build a real, double-clickable `.app`:

```bash
./scripts/setup-signing.sh    # once — stable signing so permissions persist
./scripts/make-app.sh         # → build/PrivoVoice-Dev.app
open build/PrivoVoice-Dev.app
```

Local builds are a separate **PrivoVoice Dev** app (bundle id
`com.privovoice.app.dev`, a "DEV" badge on the icon and in the menu bar, the git
commit in Settings → Version), so they never get mixed up with an installed
release. A dev build keeps its own settings in
`~/Library/Application Support/PrivoVoice Dev/` (seeded from the release's on
first launch) and shares the downloaded models. Quit one before using the
other — both respond to the same hotkeys. `./scripts/make-app.sh --release`
builds the shipping `PrivoVoice.app`, which is what `make-dmg.sh` packages.

Then follow the onboarding: pick a use case, download the recommended model,
grant the two permissions below, and **hold `fn`** (or your favorite key) to dictate.

## 📦 Distribute

```bash
./scripts/make-dmg.sh         # → dist/PrivoVoice-<version>.dmg
```

Builds a drag-and-drop DMG (app + Applications shortcut, volume icon included).
The script auto-picks the best signing tier it finds:

- **Developer ID Application** identity in your keychain → everything is
  re-signed with the hardened runtime + timestamp and the DMG itself is signed.
  If notarization credentials exist — a notarytool keychain profile (set up once
  with `xcrun notarytool store-credentials privovoice`; override the name via
  `NOTARY_PROFILE`) or `NOTARY_KEY`/`NOTARY_KEY_ID`/`NOTARY_ISSUER` env vars —
  the DMG is also notarized and stapled, so it opens cleanly on any Mac.
- **Otherwise** → the dev/ad-hoc signature from `make-app.sh` is kept: fine for
  your own machines, but recipients must right-click the app → **Open** once.

Pushing a `v*` tag runs the same script on CI
([release workflow](.github/workflows/release.yml)) and attaches the DMG to the
GitHub release automatically. CI has no signing identity yet, so those DMGs are
ad-hoc signed (right-click → Open caveat applies) — a locally built Developer ID
DMG is the better artifact until signing secrets are configured.

## 🔒 Permissions

1. **Microphone** — to hear you.
2. **Accessibility** — for the push-to-talk hotkey and to paste the transcript. The same permission lets
   PrivoVoice read the few characters just before the cursor to decide whether a space is needed; they are
   used for that decision only and are never stored, logged or sent anywhere.

<details>
<summary><b>Why no Input Monitoring?</b></summary>

The hotkey is a **consuming `CGEventTap`** (`kCGEventTapOptionDefault`) — the same
approach [Handy](https://github.com/cjpais/Handy) and OpenSuperWhisper use. A
*consuming* tap requires **Accessibility**, not Input Monitoring (only a passive
`.listenOnly` tap needs Input Monitoring). Since Accessibility is already needed
to paste, the hotkey costs no extra permission — and because the tap *consumes*
the trigger, any key/chord works (including `fn`, `fn`+Space, bare keys) without
typing while you dictate. Default is **hold `fn`**.
</details>

<details>
<summary><b>Stable signing (so grants persist across rebuilds)</b></summary>

`make-app.sh` signs with the self-signed **PrivoVoice Dev** identity created by
`setup-signing.sh` (needs Homebrew `openssl@3`; the first `codesign` shows one
keychain prompt — click **Always Allow**). Ad-hoc signing changes identity every
build, so macOS would forget your grants — that's what the stable identity fixes.
Local dev only; use a Developer ID + notarization to distribute.
</details>

## 🏗️ Architecture

Two processes, so a crash or hang in the (beta) Core AI runtime can't take the UI
down — the native equivalent of how Handy isolates its Rust core:

```mermaid
flowchart LR
    UI["🖥️ PrivoVoice · UI process<br/>menu bar · hotkey · mic · HUD · paste<br/><i>holds Mic + Accessibility</i>"]
    ENG["⚙️ PrivoVoiceHelper · engine process<br/>loads the .aimodel · drives Voixful<br/><i>no permissions — audio in, text out</i>"]
    UI -->|"begin / audio frames →"| ENG
    ENG -->|"← partial / final text"| UI
```

<details>
<summary><b>Targets & the reusable core</b></summary>

The app splits into portable and macOS-only pieces so the non-UI logic could power a future iOS app too:

- **`PrivoVoiceKit`** *(portable)* — model catalog, download/store, settings, `AudioCapture`, `DictationController`, the `DictationEngine` protocol + in-process engine, usage telemetry (all local), and the optional transcript formatter (`Formatting/`: MLX LLM with prefix-KV caching). No AppKit/SwiftUI.
- **`PrivoVoiceIPC`** *(portable)* — the tiny stdio wire protocol shared by both processes.
- **`PrivoVoiceApp`** *(macOS)* — SwiftUI UI (Dashboard + Settings + Models + Storage), onboarding, HUD, menu bar, hotkey, paste, and the sidecar-spawning engine.
- **`PrivoVoiceHelper`** *(macOS)* — the resident engine process (the sidecar); also hosts the resident formatter LLM when transcript polish is on.

The split hides behind the `DictationEngine` protocol: macOS injects the sidecar;
a future iOS app reuses `PrivoVoiceKit` with the in-process engine instead — no
other change.
</details>

## 🌐 Website

**[austinjiangh.github.io/PrivoVoice](https://privovoice.com/)** —
the marketing site lives in this repo at [`docs/`](docs/), a single static page
(plus [`llms.txt`](docs/llms.txt) for AI crawlers) served via GitHub Pages.

## 🌱 Built on Voixful

PrivoVoice is the app; **[Voixful](https://github.com/AustinJiangH/voixful) is the
engine.** Voixful is an open-source, `SpeechAnalyzer`-shaped API over local speech
models on Apple Silicon (Core AI) — it handles mel extraction, model loading, and
transcription across every backend (Nemotron, Parakeet, Granite, Canary, Whisper, …).
PrivoVoice adds the product on top: the push-to-talk UX, model management, the
floating HUD, auto-polish, the dashboard, and the two-process sandboxing.

> Want to build your own on-device speech app? Start with **[Voixful](https://github.com/AustinJiangH/voixful)**.
> Just want to dictate? That's **PrivoVoice**. 💚

## 📄 License

PrivoVoice © 2026 Austin Jiang, **Apache-2.0** (see [`LICENSE`](LICENSE)) — code,
website, the lot. Built on [Voixful](https://github.com/AustinJiangH/voixful)
(also Apache-2.0). The window's heading font, [Figtree](https://github.com/erikdkennedy/figtree),
is bundled under the SIL Open Font License 1.1 (`Sources/PrivoVoiceApp/Resources/Fonts/OFL.txt`).

Model **weights** are downloaded separately and carry their own upstream licenses
(CC-BY-4.0 · Apache-2.0 · MIT · NVIDIA Open Model License) — see each model card
on Hugging Face. Keep the weights' licenses separate from this Apache-2.0 code
when you redistribute.
