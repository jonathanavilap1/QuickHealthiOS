import SwiftUI

struct RootView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if environment.idToken == nil {
                LoginView(environment: environment)
            } else if environment.requiresBiometricUnlock {
                BiometricUnlockView(environment: environment)
            } else {
                NavigationStack {
                    ExamLookupView(environment: environment)
                }
            }
        }
        .tint(AppTheme.accent(for: colorScheme))
        .preferredColorScheme(.light)
    }
}
