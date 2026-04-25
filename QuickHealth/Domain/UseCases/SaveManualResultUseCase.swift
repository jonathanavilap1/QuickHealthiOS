import Foundation

struct SaveManualResultUseCase {
    private let repository: ExamRepository

    init(repository: ExamRepository) {
        self.repository = repository
    }

    func execute(
        patientId: String,
        resultId: String,
        rows: [ManualResultRow],
        notes: String,
        source: String,
        idToken: String
    ) async throws -> ManualSaveResponse {
        try await repository.saveManualResult(
            patientId: patientId,
            resultId: resultId,
            rows: rows,
            notes: notes,
            source: source,
            idToken: idToken
        )
    }
}
