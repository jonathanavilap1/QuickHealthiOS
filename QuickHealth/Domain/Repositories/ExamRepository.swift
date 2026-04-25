import Foundation

protocol ExamRepository {
    func lookupExam(code: String, idToken: String) async throws -> ExamLookupResult
    func fetchResultDetails(patientId: String, resultId: String, idToken: String) async throws -> ExamLookupResult
    func fetchLabSettings(idToken: String) async throws -> LabSettings
    func fetchPatientStudies(patientId: String, idToken: String) async throws -> [PatientStudyListItem]
    func fetchPatientResults(patientId: String, idToken: String) async throws -> [PatientResultListItem]
    func extractManualRowsWithAI(images: [Data], idToken: String) async throws -> [ManualResultRow]
    func saveManualResult(
        patientId: String,
        resultId: String,
        rows: [ManualResultRow],
        notes: String,
        source: String,
        idToken: String
    ) async throws -> ManualSaveResponse
}
