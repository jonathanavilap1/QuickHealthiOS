import SwiftUI

struct BiometricUnlockView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: LoginViewModel

    init(environment: AppEnvironment) {
        _viewModel = StateObject(wrappedValue: LoginViewModel(environment: environment))
    }

    var body: some View {
        ZStack {
            AppBackground(colorScheme: colorScheme)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "faceid")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(AppTheme.brandPrimaryText(for: colorScheme))

                Text("Sesion protegida")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.brandPrimaryText(for: colorScheme))

                Text("Usa biometria para continuar sin volver a iniciar sesion.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.brandSecondaryText(for: colorScheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.danger(for: colorScheme))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Button {
                    Task {
                        await viewModel.unlockWithBiometrics()
                    }
                } label: {
                    HStack {
                        if viewModel.isLoading {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(viewModel.biometricUnlockButtonTitle)
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent(for: colorScheme))
                .disabled(viewModel.isLoading)
                .padding(.horizontal, 24)

                Button("Cerrar sesion") {
                    viewModel.logout()
                }
                .foregroundStyle(AppTheme.brandPrimaryText(for: colorScheme))
                .padding(.top, 4)
            }
        }
    }
}
