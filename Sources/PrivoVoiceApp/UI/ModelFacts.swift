// Plain-words wording for model facts shown in the window (model cards, the
// onboarding model step). Pure functions, so they're unit-tested.

import Foundation
import PrivoVoiceKit

enum ModelFacts {
    /// "35 s", "24 min", "1 min 30 s", "2 h", "1 h 30 min".
    static func durationText(seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m > 0 { return s > 0 ? "\(m) min \(s) s" : "\(m) min" }
        return "\(s) s"
    }

    /// The single-pass audio limit as a short fact: "Up to 35 s per pass", or
    /// "No length limit" for a streaming model (`maxAudioSeconds == nil`).
    static func audioLimitText(maxAudioSeconds: Double?) -> String {
        guard let seconds = maxAudioSeconds else { return "No length limit" }
        return "Up to \(durationText(seconds: seconds)) per pass"
    }

    /// The one-line explanation that goes with `audioLimitText` (tooltip /
    /// VoiceOver hint). Reassuring, not a warning: longer audio is segmented.
    static func audioLimitHelp(maxAudioSeconds: Double?) -> String {
        maxAudioSeconds == nil
            ? "Streams as you speak, so a dictation can run as long as you like."
            : "Longer dictation is split automatically; nothing is cut off."
    }
}

extension ModelSpec {
    var audioLimitText: String { ModelFacts.audioLimitText(maxAudioSeconds: maxAudioSeconds) }
    var audioLimitHelp: String { ModelFacts.audioLimitHelp(maxAudioSeconds: maxAudioSeconds) }
}
