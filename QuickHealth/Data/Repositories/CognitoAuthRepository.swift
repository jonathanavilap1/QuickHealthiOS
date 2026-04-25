import Foundation

final class CognitoAuthRepository: AuthRepository {
    private struct LoginRequest: Encodable {
        let AuthFlow: String
        let ClientId: String
        let AuthParameters: [String: String]
    }

    private struct LoginResponse: Decodable {
        struct AuthenticationResultPayload: Decodable {
            let IdToken: String?
            let AccessToken: String?
            let RefreshToken: String?
            let ExpiresIn: Int?
        }

        let AuthenticationResult: AuthenticationResultPayload?
        let message: String?
        let __type: String?
    }

    private let sessionKey = "quickhealth.session"

    func login(username: String, password: String) async throws -> SessionToken {
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else {
            throw APIError.validation("Usuario y contrasena son obligatorios")
        }

        let payload = LoginRequest(
            AuthFlow: "USER_PASSWORD_AUTH",
            ClientId: AppConfig.cognitoClientId,
            AuthParameters: [
                "USERNAME": username,
                "PASSWORD": password,
            ]
        )

        let parsed = try await initiateAuth(payload)
        guard let idToken = parsed.AuthenticationResult?.IdToken else {
            throw APIError.server("No se recibio token de autenticacion")
        }

        return SessionToken(
            idToken: idToken,
            accessToken: parsed.AuthenticationResult?.AccessToken,
            refreshToken: parsed.AuthenticationResult?.RefreshToken,
            expiresAt: makeExpiryDate(expiresIn: parsed.AuthenticationResult?.ExpiresIn)
        )
    }

    func refreshSession(current: SessionToken) async throws -> SessionToken {
        guard let refreshToken = current.refreshToken,
              !refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw APIError.unauthorized
        }

        let payload = LoginRequest(
            AuthFlow: "REFRESH_TOKEN_AUTH",
            ClientId: AppConfig.cognitoClientId,
            AuthParameters: [
                "REFRESH_TOKEN": refreshToken,
            ]
        )

        let parsed = try await initiateAuth(payload)
        guard let idToken = parsed.AuthenticationResult?.IdToken else {
            throw APIError.unauthorized
        }

        return SessionToken(
            idToken: idToken,
            accessToken: parsed.AuthenticationResult?.AccessToken ?? current.accessToken,
            refreshToken: parsed.AuthenticationResult?.RefreshToken ?? current.refreshToken,
            expiresAt: makeExpiryDate(expiresIn: parsed.AuthenticationResult?.ExpiresIn)
        )
    }

    func saveSession(_ session: SessionToken) {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: sessionKey)
        }
    }

    func getCurrentSession() -> SessionToken? {
        guard let data = UserDefaults.standard.data(forKey: sessionKey) else {
            return nil
        }

        return try? JSONDecoder().decode(SessionToken.self, from: data)
    }

    func clearSession() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
    }

    private func initiateAuth(_ payload: LoginRequest) async throws -> LoginResponse {
        var request = URLRequest(url: AppConfig.cognitoAuthURL)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(payload)
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "AWSCognitoIdentityProviderService.InitiateAuth",
            forHTTPHeaderField: "X-Amz-Target"
        )

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.network("Respuesta invalida de Cognito")
            }

            let parsed = try JSONDecoder().decode(LoginResponse.self, from: data)

            guard (200...299).contains(httpResponse.statusCode) else {
                let rawError = parsed.message ?? parsed.__type ?? "No autorizado"
                if rawError.localizedCaseInsensitiveContains("NotAuthorized") {
                    throw APIError.unauthorized
                }
                throw APIError.server(rawError)
            }

            return parsed
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }

    private func makeExpiryDate(expiresIn: Int?) -> Date? {
        guard let expiresIn else { return nil }
        return Date().addingTimeInterval(TimeInterval(expiresIn))
    }
}
