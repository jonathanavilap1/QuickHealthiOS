import Foundation
import LocalAuthentication

final class BiometricAuthService {
    var isAvailable: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    var unlockButtonTitle: String {
        switch currentBiometryType() {
        case .faceID:
            return "Desbloquear con Face ID"
        case .touchID:
            return "Desbloquear con Touch ID"
        default:
            return "Desbloquear"
        }
    }

    func authenticate(reason: String) async throws {
        let context = LAContext()
        context.localizedCancelTitle = "Cancelar"

        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            throw APIError.validation("Este dispositivo no tiene biometria disponible")
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, evaluationError in
                if let evaluationError {
                    continuation.resume(throwing: APIError.validation(evaluationError.localizedDescription))
                    return
                }

                if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: APIError.validation("No se pudo validar biometria"))
                }
            }
        }
    }

    private func currentBiometryType() -> LABiometryType {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return context.biometryType
    }
}
