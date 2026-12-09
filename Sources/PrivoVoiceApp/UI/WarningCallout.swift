// A legible inline warning: a tinted, outlined box with a solid warning icon,
// the message in normal text, and an optional action button.

import SwiftUI

struct WarningCallout: View {
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        Callout(message: message, tone: .warning, actionTitle: actionTitle, action: action)
    }
}

#if DEBUG
#Preview("WarningCallout") {
    VStack(spacing: 12) {
        WarningCallout(message: "Formatting is on but the model isn't installed — "
                       + "transcripts are delivered unformatted.",
                       actionTitle: "Download", action: {})
        WarningCallout(message: "No microphone is configured.")
    }
    .padding(24)
    .frame(width: 520)
}
#endif
