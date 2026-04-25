import Foundation
import Combine

@MainActor
final class LoginViewModel: ObservableObject {
    @Published var username = ""
    @Published var password = ""
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func login() async {
        errorMessage = nil

        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else {
            errorMessage = "Ingresa usuario y contrasena para continuar."
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            try await environment.login(
                username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
        } catch let apiError as APIError {
            if case .unauthorized = apiError {
                errorMessage = "Usuario o contrasena incorrectos"
                return
            }
            errorMessage = apiError.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var biometricUnlockButtonTitle: String {
        environment.biometricUnlockButtonTitle
    }

    func unlockWithBiometrics() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            try await environment.unlockWithBiometrics()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func logout() {
        environment.logout()
    }
}
