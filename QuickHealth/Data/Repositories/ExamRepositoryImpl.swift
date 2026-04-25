import Foundation

final class ExamRepositoryImpl: ExamRepository {
    private struct LookupBody: Encodable {
        let code: String
    }

    private struct AIExtractImageBody: Encodable {
        let mimeType: String
        let base64Data: String
    }

    private struct AIExtractBody: Encodable {
        let images: [AIExtractImageBody]
    }

    private struct AIExtractResponse: Decodable {
        let rows: [ManualResultRow]
    }

    private struct SaveManualBody: Encodable {
        let rows: [ManualResultRow]
        let notes: String
        let source: String
        let confirmed: Bool
    }

    private let apiClient: APIClient

    init(apiClient: APIClient = APIClient()) {
        self.apiClient = apiClient
    }

    func lookupExam(code: String, idToken: String) async throws -> ExamLookupResult {
        let body = try JSONEncoder().encode(LookupBody(code: code))
        let data = try await apiClient.request(
            path: "/lab/results/lookup",
            method: "POST",
            idToken: idToken,
            body: body
        )

        do {
            return try JSONDecoder().decode(ExamLookupResult.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    func fetchResultDetails(patientId: String, resultId: String, idToken: String) async throws -> ExamLookupResult {
        let data = try await apiClient.request(
            path: "/lab/patients/\(patientId)/results/\(resultId)/manual",
            method: "GET",
            idToken: idToken
        )

        do {
            return try JSONDecoder().decode(ExamLookupResult.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    func fetchLabSettings(idToken: String) async throws -> LabSettings {
        let data = try await apiClient.request(
            path: "/lab/settings",
            method: "GET",
            idToken: idToken
        )

        do {
            return try JSONDecoder().decode(LabSettings.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    func fetchPatientStudies(patientId: String, idToken: String) async throws -> [PatientStudyListItem] {
        let data = try await apiClient.request(
            path: "/lab/patients/\(patientId)/studies",
            method: "GET",
            idToken: idToken
        )

        do {
            let response = try JSONDecoder().decode(PatientStudiesListResponse.self, from: data)
            return response.studies
        } catch {
            throw APIError.decoding
        }
    }

    func fetchPatientResults(patientId: String, idToken: String) async throws -> [PatientResultListItem] {
        let data = try await apiClient.request(
            path: "/lab/patients/\(patientId)/results",
            method: "GET",
            idToken: idToken
        )

        do {
            let response = try JSONDecoder().decode(PatientResultsListResponse.self, from: data)
            return response.results
        } catch {
            throw APIError.decoding
        }
    }

    func extractManualRowsWithAI(images: [Data], idToken: String) async throws -> [ManualResultRow] {
        let payloadImages = images
            .filter { !$0.isEmpty }
            .prefix(3)
            .map {
                AIExtractImageBody(
                    mimeType: "image/jpeg",
                    base64Data: $0.base64EncodedString()
                )
            }

        guard !payloadImages.isEmpty else {
            return []
        }

        let body = try JSONEncoder().encode(AIExtractBody(images: Array(payloadImages)))
        let data = try await apiClient.request(
            path: "/lab/results/manual/extract-ai",
            method: "POST",
            idToken: idToken,
            body: body
        )

        do {
            return try JSONDecoder().decode(AIExtractResponse.self, from: data).rows
        } catch {
            throw APIError.decoding
        }
    }

    func saveManualResult(
        patientId: String,
        resultId: String,
        rows: [ManualResultRow],
        notes: String,
        source: String,
        idToken: String
    ) async throws -> ManualSaveResponse {
        let payload = SaveManualBody(rows: rows, notes: notes, source: source, confirmed: true)
        let body = try JSONEncoder().encode(payload)
        let data = try await apiClient.request(
            path: "/lab/patients/\(patientId)/results/\(resultId)/manual",
            method: "PUT",
            idToken: idToken,
            body: body
        )

        do {
            return try JSONDecoder().decode(ManualSaveResponse.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }
}
