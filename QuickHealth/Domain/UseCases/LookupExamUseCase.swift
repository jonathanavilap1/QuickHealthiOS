import Foundation

struct LookupExamUseCase {
    private let repository: ExamRepository

    init(repository: ExamRepository) {
        self.repository = repository
    }

    func execute(code: String, idToken: String) async throws -> ExamLookupResult {
        try await repository.lookupExam(code: code, idToken: idToken)
    }
}
