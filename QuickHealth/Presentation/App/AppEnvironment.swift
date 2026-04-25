import Foundation
import Combine

@MainActor
final class AppEnvironment: ObservableObject {
    let authRepository: AuthRepository
    let examRepository: ExamRepository
    let ocrService: OCRServicing
    let biometricAuthService: BiometricAuthService

    let loginUseCase: LoginUseCase
    let lookupExamUseCase: LookupExamUseCase
    let saveManualUseCase: SaveManualResultUseCase

    @Published private(set) var session: SessionToken?
    @Published private(set) var requiresBiometricUnlock = false
    private var refreshTask: Task<SessionToken, Error>?

    init(
        authRepository: AuthRepository? = nil,
        examRepository: ExamRepository? = nil,
        ocrService: OCRServicing? = nil,
        biometricAuthService: BiometricAuthService? = nil
    ) {
        let resolvedAuthRepository = authRepository ?? CognitoAuthRepository()
        let resolvedExamRepository = examRepository ?? ExamRepositoryImpl()
        let resolvedOcrService = ocrService ?? OCRService()
        let resolvedBiometricAuthService = biometricAuthService ?? BiometricAuthService()

        self.authRepository = resolvedAuthRepository
        self.examRepository = resolvedExamRepository
        self.ocrService = resolvedOcrService
        self.biometricAuthService = resolvedBiometricAuthService

        self.loginUseCase = LoginUseCase(repository: resolvedAuthRepository)
        self.lookupExamUseCase = LookupExamUseCase(repository: resolvedExamRepository)
        self.saveManualUseCase = SaveManualResultUseCase(repository: resolvedExamRepository)

        self.session = resolvedAuthRepository.getCurrentSession()
        self.requiresBiometricUnlock = self.session != nil && resolvedBiometricAuthService.isAvailable
    }

    var idToken: String? {
        session?.idToken
    }

    func validIdToken() async throws -> String {
        guard let currentSession = session else {
            throw APIError.unauthorized
        }

        if shouldRefreshSession(currentSession) {
            let refreshed = try await refreshSession(force: true)
            return refreshed.idToken
        }

        return currentSession.idToken
    }

    func login(username: String, password: String) async throws {
        let token = try await loginUseCase.execute(username: username, password: password)
        authRepository.saveSession(token)
        session = token
        requiresBiometricUnlock = false
    }

    func logout() {
        authRepository.clearSession()
        session = nil
        requiresBiometricUnlock = false
    }

    var biometricUnlockButtonTitle: String {
        biometricAuthService.unlockButtonTitle
    }

    func unlockWithBiometrics() async throws {
        guard requiresBiometricUnlock else { return }
        try await biometricAuthService.authenticate(reason: "Desbloquear QuickHealth")
        requiresBiometricUnlock = false
    }

    private func refreshSession(force: Bool) async throws -> SessionToken {
        guard let currentSession = session else {
            throw APIError.unauthorized
        }

        if !force, !shouldRefreshSession(currentSession) {
            return currentSession
        }

        guard currentSession.refreshToken != nil else {
            throw APIError.unauthorized
        }

        if let activeRefreshTask = refreshTask {
            return try await activeRefreshTask.value
        }

        let task = Task { [authRepository] in
            try await authRepository.refreshSession(current: currentSession)
        }

        refreshTask = task
        defer { refreshTask = nil }

        do {
            let refreshedSession = try await task.value
            authRepository.saveSession(refreshedSession)
            session = refreshedSession
            return refreshedSession
        } catch {
            logout()
            throw error
        }
    }

    private func shouldRefreshSession(_ session: SessionToken) -> Bool {
        let now = Date()
        let refreshLeeway: TimeInterval = 180

        if let expiresAt = session.expiresAt {
            return now.addingTimeInterval(refreshLeeway) >= expiresAt
        }

        if let jwtExpiry = tokenExpirationDate(from: session.idToken) {
            return now.addingTimeInterval(refreshLeeway) >= jwtExpiry
        }

        // If expiry cannot be determined but refresh token exists, try refreshing to avoid random unauthorized errors.
        return session.refreshToken != nil
    }

    private func tokenExpirationDate(from jwt: String) -> Date? {
        let segments = jwt.split(separator: ".")
        guard segments.count == 3 else { return nil }

        var payload = String(segments[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let remainder = payload.count % 4
        if remainder != 0 {
            payload += String(repeating: "=", count: 4 - remainder)
        }

        guard let payloadData = Data(base64Encoded: payload),
              let json = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
              let exp = json["exp"] as? TimeInterval else {
            return nil
        }

        return Date(timeIntervalSince1970: exp)
    }
}
