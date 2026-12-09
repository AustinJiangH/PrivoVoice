// Maps app domain state → status colors. `DictationPhase.statusColor` is the
// window's (sidebar footer, onboarding); `RecordingProgress` colors belong to
// the HUD and stay on its own palette. Lives in the app target because it maps
// PrivoVoiceKit types to SwiftUI Colors.

import SwiftUI
import PrivoVoiceKit

extension DictationPhase {
    /// Status-dot color for the phase in the main window.
    var statusColor: Color {
        switch self {
        case .idle: return Theme.iconIdle
        case .listening: return Theme.success
        case .transcribing, .polishing: return Theme.warning
        }
    }
}

extension RecordingProgress {
    /// HUD tint for the amplitude meter + timer, keyed to how close we are to the
    /// active model's single-pass limit.
    var tint: Color {
        switch status {
        case .over: return HUDTheme.danger
        case .warning: return HUDTheme.warning
        case .normal, .streaming: return HUDTheme.positive
        }
    }

    /// Color for the transient secondary label (near/over limit, minute mark).
    var secondaryColor: Color {
        switch status {
        case .over: return HUDTheme.danger
        case .warning: return HUDTheme.warning
        case .normal, .streaming: return HUDTheme.warning   // minute-mark reminder
        }
    }
}
