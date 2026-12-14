// What the tray menu's model row says: a short status label and the colour of
// the dot in front of it. A pure mapping from state the app already has
// (AppState, ModelStore, settings) so it can be tested without a window.

import AppKit
import PrivoVoiceKit

struct TrayStatus: Equatable {
    /// The dot's colour, by meaning. Colours come from the window's status
    /// palette (`Theme+Status.swift`) so the tray agrees with the sidebar.
    enum Tone: Equatable {
        /// Nothing selected: grey.
        case neutral
        /// Ready to dictate: green.
        case ready
        /// Needs the user: amber.
        case attention
        /// Mic is live: the palette's listening colour.
        case recording
        /// Transcribing, polishing, warming up: the palette's working colour.
        case working
    }

    let label: String
    let tone: Tone

    /// The inputs, gathered in one place so tests can build any combination.
    struct Inputs: Equatable {
        var hasSelection: Bool
        var isInstalled: Bool
        var needsUpdate: Bool
        /// Accessibility is granted (the shortcut tap and paste both need it).
        var accessibilityGranted: Bool
        /// The global shortcut is installed (false while paused or ungranted).
        var shortcutActive: Bool
        var phase: DictationPhase
        var isModelWarming: Bool
    }

    /// A running dictation wins (it can only run with a usable model); then
    /// whatever stops the next one from working; else "Ready".
    static func make(_ s: Inputs) -> TrayStatus {
        switch s.phase {
        case .listening: return TrayStatus(label: "Listening…", tone: .recording)
        case .transcribing:
            return s.isModelWarming
                ? TrayStatus(label: "Warming up…", tone: .working)
                : TrayStatus(label: "Transcribing…", tone: .working)
        case .polishing: return TrayStatus(label: "Polishing…", tone: .working)
        case .idle: break
        }
        if !s.hasSelection { return TrayStatus(label: "No model selected", tone: .neutral) }
        if s.needsUpdate { return TrayStatus(label: "Needs an update", tone: .attention) }
        if !s.isInstalled { return TrayStatus(label: "Not installed", tone: .attention) }
        if !s.accessibilityGranted {
            return TrayStatus(label: "Shortcut off — needs Accessibility", tone: .attention)
        }
        if !s.shortcutActive { return TrayStatus(label: "Shortcut paused", tone: .attention) }
        return TrayStatus(label: "Ready", tone: .ready)
    }
}

extension TrayStatus.Tone {
    /// The palette token for this tone (same tokens as `DictationPhase.statusColor`).
    var token: Adaptive {
        switch self {
        case .neutral: return Palette.iconIdle
        case .ready, .recording: return Palette.success
        case .attention, .working: return Palette.warning
        }
    }

    /// A small filled circle as a NON-template image: a menu draws template
    /// images in the text colour, so a tinted symbol would lose its colour.
    /// Drawn per appearance through the palette's adaptive values.
    var dotImage: NSImage {
        let token = self.token
        let diameter: CGFloat = 8
        let image = NSImage(size: NSSize(width: diameter + 2, height: diameter + 2), flipped: false) { rect in
            let match = NSAppearance.currentDrawing().bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isHighContrast = match == .accessibilityHighContrastAqua
                || match == .accessibilityHighContrastDarkAqua
            token.resolve(dark: isDark, highContrast: isHighContrast).nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
