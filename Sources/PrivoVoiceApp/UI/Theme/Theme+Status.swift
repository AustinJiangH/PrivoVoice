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
    /// HUD tint for the amplitude meter + timer. Always the calm "listening"
    /// green: passing the model's single-pass window is not a problem (the audio
    /// is segmented and everything is transcribed), so the colour never changes.
    var tint: Color { HUDTheme.positive }

    /// Color for the transient secondary note (segment count, minute mark) —
    /// quiet secondary text, never a warning colour.
    var secondaryColor: Color { Color(nsColor: .secondaryLabelColor) }
}
