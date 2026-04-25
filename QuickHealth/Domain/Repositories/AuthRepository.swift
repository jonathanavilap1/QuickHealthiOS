import Foundation

protocol AuthRepository {
    func login(username: String, password: String) async throws -> SessionToken
    func refreshSession(current: SessionToken) async throws -> SessionToken
    func saveSession(_ session: SessionToken)
    func getCurrentSession() -> SessionToken?
    func clearSession()
}
