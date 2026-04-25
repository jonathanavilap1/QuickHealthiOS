import Foundation

struct LoginUseCase {
    private let repository: AuthRepository

    init(repository: AuthRepository) {
        self.repository = repository
    }

    func execute(username: String, password: String) async throws -> SessionToken {
        try await repository.login(username: username, password: password)
    }
}
