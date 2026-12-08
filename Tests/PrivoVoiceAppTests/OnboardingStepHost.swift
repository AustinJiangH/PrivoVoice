// Hosts a single onboarding step the way `OnboardingView` lays it out (centred,
// max 560 wide, 28 pt padding, on the onboarding background), so individual
// steps can be snapshotted without walking the flow.

import SwiftUI
@testable import PrivoVoiceApp

struct OnboardingStepHost<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: 560, maxHeight: .infinity)
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.backgroundTint.ignoresSafeArea())
    }
}
