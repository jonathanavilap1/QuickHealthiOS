import Foundation
import Combine

@MainActor
final class ExamLookupViewModel: ObservableObject {
    private let genericNotFoundMessage = "No se encontro un resultado con ese codigo."

    @Published var examCode = ""
    @Published var lookupResult: ExamLookupResult?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var reviewedPatientInfo = false

    private let environment: AppEnvironment
    private static let iso8601WithFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601WithoutFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    private static let fallbackTimeZoneIdentifiers = [
        "America/Mexico_City"
    ]

    private struct StudyLabelSequenceItem {
        let key: String
        let timestamp: TimeInterval
        let studyId: String
    }

    private struct ResultLabelSequenceItem {
        let resultId: String
        let timestamp: TimeInterval
        let studyId: String
    }

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func clearResult() {
        lookupResult = nil
        reviewedPatientInfo = false
        errorMessage = nil
    }

    func resetForNewStudy() {
        examCode = ""
        clearResult()
    }

    func applyScannedCode(_ code: String) {
        examCode = code
    }

    func lookupExam() async {
        errorMessage = nil
        reviewedPatientInfo = false

        let idToken: String
        do {
            idToken = try await environment.validIdToken()
        } catch {
            environment.logout()
            errorMessage = APIError.unauthorized.localizedDescription
            return
        }

        let normalizedCode = examCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedCode.isEmpty else {
            errorMessage = "Ingresa o escanea el codigo del examen."
            return
        }
        let shouldUseLabelFlowFirst = isLikelyStudyLabelCode(normalizedCode)

        isLoading = true
        defer { isLoading = false }

        var notFoundMessage: String?

        if shouldUseLabelFlowFirst {
            do {
                if let resolvedFromLabel = try await resolveLookupFromLabelCode(
                    originalCode: normalizedCode,
                    idToken: idToken
                ) {
                    lookupResult = resolvedFromLabel
                    if let resolvedCode = resolvedFromLabel.resolvedCode, !resolvedCode.isEmpty {
                        examCode = resolvedCode
                    }
                    return
                }
            } catch let apiError as APIError {
                switch apiError {
                case .notFound:
                    notFoundMessage = genericNotFoundMessage
                case .unauthorized:
                    environment.logout()
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                default:
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                }
            } catch {
                lookupResult = nil
                errorMessage = error.localizedDescription
                return
            }
        }

        let candidateCodes = shouldUseLabelFlowFirst ? [] : buildLookupCandidates(from: normalizedCode)

        for code in candidateCodes {
            do {
                let result = try await environment.lookupExamUseCase.execute(
                    code: code,
                    idToken: idToken
                )
                lookupResult = result
                if examCode != code {
                    examCode = code
                }
                return
            } catch let apiError as APIError {
                switch apiError {
                case .notFound:
                    notFoundMessage = genericNotFoundMessage
                    continue
                case .unauthorized:
                    environment.logout()
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                default:
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                }
            } catch {
                lookupResult = nil
                errorMessage = error.localizedDescription
                return
            }
        }

        if !shouldUseLabelFlowFirst {
            do {
                if let resolvedFromLabel = try await resolveLookupFromLabelCode(
                    originalCode: normalizedCode,
                    idToken: idToken
                ) {
                    lookupResult = resolvedFromLabel
                    if let resolvedCode = resolvedFromLabel.resolvedCode, !resolvedCode.isEmpty {
                        examCode = resolvedCode
                    }
                    return
                }
            } catch let apiError as APIError {
                switch apiError {
                case .notFound:
                    notFoundMessage = genericNotFoundMessage
                case .unauthorized:
                    environment.logout()
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                default:
                    lookupResult = nil
                    errorMessage = apiError.localizedDescription
                    return
                }
            } catch {
                lookupResult = nil
                errorMessage = error.localizedDescription
                return
            }
        }

        lookupResult = nil
        errorMessage = notFoundMessage ?? genericNotFoundMessage
    }

    private func buildLookupCandidates(from code: String) -> [String] {
        var candidates: [String] = []
        var seen = Set<String>()

        func appendCandidate(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if seen.insert(trimmed).inserted {
                candidates.append(trimmed)
            }
        }

        appendCandidate(code)

        let compact = code.replacingOccurrences(of: " ", with: "")
        appendCandidate(compact)

        if let prefix = compact.split(separator: "|").first {
            appendCandidate(String(prefix))
        }

        if let prefix = compact.components(separatedBy: "::").first {
            appendCandidate(prefix)
        }

        let alphanumeric = compact.uppercased().filter { $0.isLetter || $0.isNumber }
        appendCandidate(alphanumeric)

        return candidates
    }

    private func isLikelyStudyLabelCode(_ code: String) -> Bool {
        let normalized = normalizeLabel(code)
        guard normalized.count > 8 else { return false }

        let suffix = normalized.suffix(8)
        guard suffix.allSatisfy({ $0.isNumber }) else { return false }

        let prefix = String(normalized.dropLast(8))
        return prefix.contains(where: { $0.isLetter })
    }

    private func resolveLookupFromLabelCode(
        originalCode: String,
        idToken: String
    ) async throws -> ExamLookupResult? {
        let normalizedLabelCode = normalizeLabel(originalCode)
        guard normalizedLabelCode.count > 8 else { return nil }

        let suffix = normalizedLabelCode.suffix(8)
        guard suffix.allSatisfy({ $0.isNumber }) else { return nil }

        let rawPatientId = String(normalizedLabelCode.dropLast(8))
        guard !rawPatientId.isEmpty else { return nil }

        let patientIdCandidates = buildPatientIdCandidates(from: rawPatientId)

        for patientId in patientIdCandidates {
            do {
                let studies = try await environment.examRepository.fetchPatientStudies(
                    patientId: patientId,
                    idToken: idToken
                )
                guard !studies.isEmpty else { continue }

                if let resolved = try await resolveLookupFromKnownPatient(
                    normalizedLabelCode: normalizedLabelCode,
                    patientId: patientId,
                    studies: studies,
                    idToken: idToken
                ) {
                    return resolved
                }

                // If this patient id resolves to studies but still no result, stop probing other id variants.
                return nil
            } catch let apiError as APIError {
                switch apiError {
                case .notFound:
                    continue
                default:
                    throw apiError
                }
            }
        }

        return nil
    }

    private func buildPatientIdCandidates(from rawPatientId: String) -> [String] {
        var candidates: [String] = []
        var seen = Set<String>()

        func append(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if seen.insert(trimmed).inserted {
                candidates.append(trimmed)
            }
        }

        let upper = rawPatientId.uppercased()

        if let firstDigitIndex = upper.firstIndex(where: { $0.isNumber }) {
            let letters = String(upper[..<firstDigitIndex])
            let digits = String(upper[firstDigitIndex...])
            if !letters.isEmpty && !digits.isEmpty && digits.allSatisfy({ $0.isNumber }) {
                append("\(letters)-\(digits)")
                append(upper)

                if digits.count > 4 {
                    let prefixDigits = String(digits.prefix(4))
                    let suffixDigits = String(digits.dropFirst(4))
                    append("\(letters)-\(prefixDigits)-\(suffixDigits)")
                }

                return candidates
            }
        }

        append(upper)

        return candidates
    }

    private func resolveLookupFromKnownPatient(
        normalizedLabelCode: String,
        patientId: String,
        studies: [PatientStudyListItem],
        idToken: String
    ) async throws -> ExamLookupResult? {
        var candidateResultIds: [String] = []
        var seenResultIds = Set<String>()

        func appendCandidateResultId(_ resultId: String?) {
            guard let resultId else { return }
            let trimmed = resultId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if seenResultIds.insert(trimmed).inserted {
                candidateResultIds.append(trimmed)
            }
        }

        let matchedStudyKeys = buildStudyKeysByLabel(
            studies: studies,
            patientId: patientId
        )[normalizedLabelCode] ?? []

        for matchedStudyKey in matchedStudyKeys {
            appendCandidateResultId(
                resolveResultId(
                    from: matchedStudyKey,
                    studies: studies
                )
            )
        }

        if !candidateResultIds.isEmpty {
            for resultId in candidateResultIds {
                if let resolved = try await resolveByResultId(
                    patientId: patientId,
                    resultId: resultId,
                    preferredFolio: nil,
                    idToken: idToken
                ) {
                    return resolved
                }
            }
        }

        // Fallback only once with canonical patient id.
        do {
            let results = try await environment.examRepository.fetchPatientResults(
                patientId: patientId,
                idToken: idToken
            )
            guard !results.isEmpty else { return nil }

            var resultsById: [String: PatientResultListItem] = [:]
            for result in results {
                resultsById[result.resultId] = result
            }

            let matchedResultIds = buildResultIdsByLabel(results: results, patientId: patientId)[normalizedLabelCode] ?? []
            guard !matchedResultIds.isEmpty else { return nil }

            for resultId in matchedResultIds {
                if let resolved = try await resolveByResultId(
                    patientId: patientId,
                    resultId: resultId,
                    preferredFolio: resultsById[resultId]?.resultFolio,
                    idToken: idToken
                ) {
                    return resolved
                }
            }
        } catch let apiError as APIError {
            if case .notFound = apiError {
                return nil
            }
            throw apiError
        }

        return nil
    }

    private func resolveByResultId(
        patientId: String,
        resultId: String,
        preferredFolio: String?,
        idToken: String
    ) async throws -> ExamLookupResult? {
        do {
            return try await environment.examRepository.fetchResultDetails(
                patientId: patientId,
                resultId: resultId,
                idToken: idToken
            )
        } catch let apiError as APIError {
            if case .notFound = apiError {
                // Continue with code-based lookup fallbacks below.
            } else {
                throw apiError
            }
        }

        if let folio = preferredFolio?.trimmingCharacters(in: .whitespacesAndNewlines),
           !folio.isEmpty {
            do {
                return try await environment.lookupExamUseCase.execute(code: folio, idToken: idToken)
            } catch let apiError as APIError {
                if case .notFound = apiError {
                    // Continue to composite lookup.
                } else {
                    throw apiError
                }
            }
        }

        do {
            let compositeCode = "QH:\(patientId):\(resultId)"
            return try await environment.lookupExamUseCase.execute(code: compositeCode, idToken: idToken)
        } catch let apiError as APIError {
            if case .notFound = apiError {
                return nil
            }
            throw apiError
        }
    }

    private func buildStudyKeysByLabel(
        studies: [PatientStudyListItem],
        patientId: String
    ) -> [String: [String]] {
        var labelToStudyKeys: [String: [String]] = [:]

        for timeZone in buildTimeZoneCandidates() {
            var groupedSequenceItems: [String: [StudyLabelSequenceItem]] = [:]
            for study in studies {
                guard let key = study.resultId ?? study.assignmentId ?? study.studyId else { continue }

                let timestamp = resolveStudyTimestamp(study: study)
                let dateCode = buildDateCode(from: Date(timeIntervalSince1970: timestamp), timeZone: timeZone)
                let item = StudyLabelSequenceItem(
                    key: key,
                    timestamp: timestamp,
                    studyId: study.studyId ?? ""
                )
                groupedSequenceItems[dateCode, default: []].append(item)
            }

            for (dateCode, items) in groupedSequenceItems {
                let orderedItems = items.sorted { lhs, rhs in
                    if lhs.timestamp != rhs.timestamp {
                        return lhs.timestamp < rhs.timestamp
                    }
                    return lhs.studyId < rhs.studyId
                }

                for (index, item) in orderedItems.enumerated() {
                    let sequenceLabel = String(format: "%02d", index + 1)
                    let generatedLabel = normalizeLabel("\(patientId)\(dateCode)\(sequenceLabel)")
                    labelToStudyKeys[generatedLabel, default: []].append(item.key)
                }
            }
        }

        return labelToStudyKeys
    }

    private func buildResultIdsByLabel(
        results: [PatientResultListItem],
        patientId: String
    ) -> [String: [String]] {
        var labelToResultIds: [String: [String]] = [:]

        for timeZone in buildTimeZoneCandidates() {
            var groupedSequenceItems: [String: [ResultLabelSequenceItem]] = [:]
            for result in results {
                guard let createdAtDate = parseISODate(result.createdAt) else { continue }

                let timestamp = createdAtDate.timeIntervalSince1970
                let dateCode = buildDateCode(from: createdAtDate, timeZone: timeZone)
                let item = ResultLabelSequenceItem(
                    resultId: result.resultId,
                    timestamp: timestamp,
                    studyId: result.studyId ?? ""
                )
                groupedSequenceItems[dateCode, default: []].append(item)
            }

            for (dateCode, items) in groupedSequenceItems {
                let orderedItems = items.sorted { lhs, rhs in
                    if lhs.timestamp != rhs.timestamp {
                        return lhs.timestamp < rhs.timestamp
                    }
                    return lhs.studyId < rhs.studyId
                }

                for (index, item) in orderedItems.enumerated() {
                    let sequenceLabel = String(format: "%02d", index + 1)
                    let generatedLabel = normalizeLabel("\(patientId)\(dateCode)\(sequenceLabel)")
                    labelToResultIds[generatedLabel, default: []].append(item.resultId)
                }
            }
        }

        return labelToResultIds
    }

    private func buildTimeZoneCandidates() -> [TimeZone] {
        var timeZones: [TimeZone] = []
        var seen = Set<String>()

        func append(_ timeZone: TimeZone?) {
            guard let timeZone else { return }
            if seen.insert(timeZone.identifier).inserted {
                timeZones.append(timeZone)
            }
        }

        append(TimeZone.current)
        append(TimeZone(secondsFromGMT: 0))
        for identifier in Self.fallbackTimeZoneIdentifiers {
            append(TimeZone(identifier: identifier))
        }

        return timeZones
    }

    private func resolveStudyTimestamp(study: PatientStudyListItem) -> TimeInterval {
        if let assignedAt = study.assignedAt,
           let assignedDate = parseISODate(assignedAt) {
            return assignedDate.timeIntervalSince1970
        }

        // Keep this deterministic when assignedAt is missing.
        return 0
    }

    private func resolveResultId(
        from matchedStudyKey: String,
        studies: [PatientStudyListItem]
    ) -> String? {
        if let studyResultId = studies.first(
            where: { ($0.resultId ?? $0.assignmentId ?? $0.studyId) == matchedStudyKey }
        )?.resultId {
            return studyResultId
        }

        return nil
    }

    private func normalizeLabel(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func parseISODate(_ value: String) -> Date? {
        if let date = Self.iso8601WithFractionalSeconds.date(from: value) {
            return date
        }
        return Self.iso8601WithoutFractionalSeconds.date(from: value)
    }

    private func buildDateCode(from date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.day, .month, .year], from: date)
        let day = String(format: "%02d", components.day ?? 0)
        let month = String(format: "%02d", components.month ?? 0)
        let year = String(format: "%02d", (components.year ?? 0) % 100)
        return "\(day)\(month)\(year)"
    }
}
