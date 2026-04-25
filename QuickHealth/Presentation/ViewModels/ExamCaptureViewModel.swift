import Foundation
import UIKit
import Combine
import SwiftUI

@MainActor
final class ExamCaptureViewModel: ObservableObject {
    enum SaveOutcome {
        case success(String)
        case failure(String)
    }

    enum RowCollection {
        case custom
        case detected
    }

    @Published var detectedRows: [EditableManualRow] = []
    @Published var customRows: [EditableManualRow] = []
    @Published var capturedImages: [UIImage] = []
    @Published var reviewAccepted = false

    @Published var isAnalyzing = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    @Published private(set) var parameterSuggestionsByRowID: [UUID: [ManualParameterSuggestion]] = [:]

    let lookupResult: ExamLookupResult
    let hasExistingManualCapture: Bool

    private let environment: AppEnvironment
    private let templateParameterKeys: Set<String>
    private let parameterCatalogByKey: [String: ManualParameterSuggestion]
    private let aiMaxImages = 3
    private let aiImageMaxDimension: CGFloat = 2200
    private let aiImageTargetBytes = 1_800_000
    private let aiImageHardMaxBytes = 4_000_000
    private var autoAppliedSuggestionByRowID: [UUID: ManualParameterSuggestion] = [:]

    init(lookupResult: ExamLookupResult, environment: AppEnvironment) {
        self.lookupResult = lookupResult
        self.environment = environment
        let templateKeys = Set(
            lookupResult.template.map { Self.normalizedParameterKey($0.parameter) }
        )
        self.templateParameterKeys = templateKeys
        self.parameterCatalogByKey = Self.makeParameterCatalog(from: lookupResult)
        self.hasExistingManualCapture = !lookupResult.result.manualRows.isEmpty || {
            guard let manualStatus = lookupResult.result.manualStatus?.lowercased() else {
                return false
            }
            return manualStatus == "draft" || manualStatus == "confirmed"
        }()
        self.detectedRows = Self.makeInitialRows(from: lookupResult, templateKeys: templateKeys)
    }

    private static func normalizedParameterKey(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
    }

    private static func normalizedText(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            ?? ""
    }

    private static func makeParameterCatalog(
        from lookupResult: ExamLookupResult
    ) -> [String: ManualParameterSuggestion] {
        func richerSuggestion(
            current: ManualParameterSuggestion?,
            candidate: ManualParameterSuggestion
        ) -> ManualParameterSuggestion {
            guard let current else { return candidate }

            let currentScore = [current.unit, current.lowerLimit, current.upperLimit]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .count
            let candidateScore = [candidate.unit, candidate.lowerLimit, candidate.upperLimit]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .count

            return candidateScore > currentScore ? candidate : current
        }

        var catalog: [String: ManualParameterSuggestion] = [:]

        for suggestion in lookupResult.parameterCatalog ?? [] {
            let key = normalizedParameterKey(suggestion.parameter)
            guard !key.isEmpty else { continue }
            catalog[key] = richerSuggestion(current: catalog[key], candidate: suggestion)
        }

        for row in lookupResult.template {
            let key = normalizedParameterKey(row.parameter)
            guard !key.isEmpty else { continue }
            let suggestion = ManualParameterSuggestion(
                parameter: row.parameter,
                parameterKey: key,
                unit: row.unit,
                lowerLimit: row.lowerLimit,
                upperLimit: row.upperLimit
            )
            catalog[key] = richerSuggestion(current: catalog[key], candidate: suggestion)
        }

        for row in lookupResult.result.manualRows {
            let key = normalizedParameterKey(row.parameter)
            guard !key.isEmpty else { continue }
            let suggestion = ManualParameterSuggestion(
                parameter: row.parameter,
                parameterKey: key,
                unit: row.unit,
                lowerLimit: row.lowerLimit,
                upperLimit: row.upperLimit
            )
            catalog[key] = richerSuggestion(current: catalog[key], candidate: suggestion)
        }

        return catalog
    }

    private static func makeInitialRows(
        from lookup: ExamLookupResult,
        templateKeys: Set<String>
    ) -> [EditableManualRow] {
        let templateRows = lookup.template.map {
            EditableManualRow(
                parameter: $0.parameter,
                value: $0.defaultValue ?? "",
                unit: $0.unit ?? "",
                lowerLimit: $0.lowerLimit ?? "",
                upperLimit: $0.upperLimit ?? "",
                isTemplateBacked: true,
                isMetadataLocked: true
            )
        }

        let manualRows = lookup.result.manualRows.map { row -> EditableManualRow in
            let key = normalizedParameterKey(row.parameter)
            let isTemplateBacked = templateKeys.contains(key)
            return EditableManualRow(
                from: row,
                isTemplateBacked: isTemplateBacked,
                isMetadataLocked: isTemplateBacked
            )
        }

        guard !templateRows.isEmpty else {
            return manualRows
        }

        var byParameter: [String: EditableManualRow] = [:]
        for row in manualRows {
            byParameter[normalizedParameterKey(row.parameter)] = row
        }

        var merged = templateRows.map { templateRow -> EditableManualRow in
            if let existing = byParameter.removeValue(
                forKey: normalizedParameterKey(templateRow.parameter)
            ) {
                return EditableManualRow(
                    parameter: templateRow.parameter,
                    value: existing.value,
                    unit: existing.unit.isEmpty ? templateRow.unit : existing.unit,
                    lowerLimit: existing.lowerLimit.isEmpty
                        ? templateRow.lowerLimit
                        : existing.lowerLimit,
                    upperLimit: existing.upperLimit.isEmpty
                        ? templateRow.upperLimit
                        : existing.upperLimit,
                    isTemplateBacked: true,
                    isMetadataLocked: true
                )
            }
            return templateRow
        }

        merged.append(contentsOf: byParameter.values)
        return merged
    }

    func addImage(_ image: UIImage) {
        capturedImages.append(image)
    }

    func addImages(_ images: [UIImage]) {
        capturedImages.append(contentsOf: images)
    }

    func removeImage(at offsets: IndexSet) {
        capturedImages.remove(atOffsets: offsets)
    }

    func removeImage(at index: Int) {
        guard capturedImages.indices.contains(index) else { return }
        capturedImages.remove(at: index)
    }

    func addCustomRow() {
        let row = EditableManualRow(
            parameter: "",
            value: "",
            isTemplateBacked: false,
            isMetadataLocked: false
        )
        customRows.insert(row, at: 0)
        parameterSuggestionsByRowID[row.id] = []
    }

    func removeCustomRow(_ row: EditableManualRow) {
        customRows.removeAll { $0.id == row.id }
        parameterSuggestionsByRowID.removeValue(forKey: row.id)
        autoAppliedSuggestionByRowID.removeValue(forKey: row.id)
    }

    func removeDetectedRow(_ row: EditableManualRow) {
        detectedRows.removeAll { $0.id == row.id }
        parameterSuggestionsByRowID.removeValue(forKey: row.id)
        autoAppliedSuggestionByRowID.removeValue(forKey: row.id)
    }

    func unlockMetadataEditing(for rowID: UUID) {
        if let index = detectedRows.firstIndex(where: { $0.id == rowID }) {
            detectedRows[index].isMetadataLocked = false
            return
        }

        if let index = customRows.firstIndex(where: { $0.id == rowID }) {
            customRows[index].isMetadataLocked = false
        }
    }

    @discardableResult
    func runOCR() async -> Bool {
        errorMessage = nil

        guard reviewAccepted else {
            errorMessage = "Debes confirmar paciente y estudio antes de capturar imagenes."
            return false
        }

        guard !capturedImages.isEmpty else {
            errorMessage = "Agrega al menos una foto para analizar."
            return false
        }

        isAnalyzing = true
        defer { isAnalyzing = false }

        do {
            let idToken = try await environment.validIdToken()
            let aiImages = prepareImagesForAI(capturedImages)
            var extractedRows: [ManualResultRow] = []

            do {
                extractedRows = try await environment.examRepository.extractManualRowsWithAI(
                    images: aiImages,
                    idToken: idToken
                )
            } catch let apiError as APIError {
                if case .unauthorized = apiError {
                    environment.logout()
                    errorMessage = apiError.localizedDescription
                    return false
                }
            }

            if extractedRows.isEmpty {
                extractedRows = try await environment.ocrService.extractRows(from: capturedImages)
            }

            if extractedRows.isEmpty {
                errorMessage = "No se detectaron parametros validos. Ajusta la foto e intenta de nuevo."
                return false
            }

            mergeExtractedRows(extractedRows)
            return true
        } catch let apiError as APIError {
            if case .unauthorized = apiError {
                environment.logout()
                errorMessage = apiError.localizedDescription
                return false
            }

            do {
                let localRows = try await environment.ocrService.extractRows(from: capturedImages)
                if localRows.isEmpty {
                    throw apiError
                }
                mergeExtractedRows(localRows)
                return true
            } catch {
                errorMessage = apiError.localizedDescription
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func prepareImagesForAI(_ images: [UIImage]) -> [Data] {
        images
            .prefix(aiMaxImages)
            .compactMap { encodeImageForAI($0) }
    }

    private func encodeImageForAI(_ image: UIImage) -> Data? {
        let resizedImage = resizeImageIfNeeded(image, maxDimension: aiImageMaxDimension)
        let qualitySteps: [CGFloat] = [0.82, 0.72, 0.62, 0.52, 0.42]

        for quality in qualitySteps {
            guard let data = resizedImage.jpegData(compressionQuality: quality) else {
                continue
            }

            if data.count <= aiImageTargetBytes {
                return data
            }
        }

        guard let fallbackData = resizedImage.jpegData(compressionQuality: 0.35),
              fallbackData.count <= aiImageHardMaxBytes else {
            return nil
        }

        return fallbackData
    }

    private func resizeImageIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let originalSize = image.size
        let currentMaxDimension = max(originalSize.width, originalSize.height)

        guard currentMaxDimension > maxDimension,
              currentMaxDimension > 0 else {
            return image
        }

        let scaleRatio = maxDimension / currentMaxDimension
        let targetSize = CGSize(
            width: floor(originalSize.width * scaleRatio),
            height: floor(originalSize.height * scaleRatio)
        )

        guard targetSize.width > 0, targetSize.height > 0 else {
            return image
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private func mergeExtractedRows(_ extractedRows: [ManualResultRow]) {
        var currentRows = detectedRows
        var indexByParameter: [String: Int] = [:]

        for (index, row) in currentRows.enumerated() {
            indexByParameter[Self.normalizedParameterKey(row.parameter)] = index
        }

        for extracted in extractedRows {
            let key = Self.normalizedParameterKey(extracted.parameter)
            if let existingIndex = indexByParameter[key] {
                currentRows[existingIndex].value = extracted.value
                if let unit = extracted.unit, !unit.isEmpty {
                    if currentRows[existingIndex].isTemplateBacked {
                        if currentRows[existingIndex].unit.isEmpty {
                            currentRows[existingIndex].unit = unit
                        }
                    } else {
                        currentRows[existingIndex].unit = unit
                    }
                }
                if let lowerLimit = extracted.lowerLimit, !lowerLimit.isEmpty,
                   currentRows[existingIndex].lowerLimit.isEmpty {
                    currentRows[existingIndex].lowerLimit = lowerLimit
                }
                if let upperLimit = extracted.upperLimit, !upperLimit.isEmpty,
                   currentRows[existingIndex].upperLimit.isEmpty {
                    currentRows[existingIndex].upperLimit = upperLimit
                }
                syncCatalogSuggestionIfNeeded(
                    for: &currentRows[existingIndex],
                    rowID: currentRows[existingIndex].id
                )
            } else {
                let isTemplateBacked = templateParameterKeys.contains(key)
                var row = EditableManualRow(
                    from: extracted,
                    isTemplateBacked: isTemplateBacked,
                    isMetadataLocked: isTemplateBacked
                )
                syncCatalogSuggestionIfNeeded(for: &row, rowID: row.id)
                currentRows.append(row)
                indexByParameter[key] = currentRows.count - 1
            }
        }

        detectedRows = currentRows
    }

    func handleParameterInputChange(for rowID: UUID, collection: RowCollection) {
        withRow(rowID, collection: collection) { row in
            syncCatalogSuggestionIfNeeded(for: &row, rowID: rowID)
        }

        let parameter = row(for: rowID, collection: collection)?.parameter ?? ""
        parameterSuggestionsByRowID[rowID] = filteredSuggestions(for: parameter)
    }

    func applySuggestion(
        _ suggestion: ManualParameterSuggestion,
        to rowID: UUID,
        collection: RowCollection
    ) {
        withRow(rowID, collection: collection) { row in
            row.parameter = suggestion.parameter
            applyCatalogSuggestion(suggestion, to: &row, rowID: rowID)
        }

        parameterSuggestionsByRowID[rowID] = []
    }

    func parameterSuggestions(for rowID: UUID) -> [ManualParameterSuggestion] {
        parameterSuggestionsByRowID[rowID] ?? []
    }

    func duplicateParameterMessage(for rowID: UUID) -> String? {
        guard let row = allRows.first(where: { $0.id == rowID }) else {
            return nil
        }

        let key = Self.normalizedParameterKey(row.parameter)
        guard !key.isEmpty else { return nil }

        return parameterCountsByKey[key, default: 0] > 1
            ? "Este parametro ya existe en la lista."
            : nil
    }

    func suggestionMetadataText(_ suggestion: ManualParameterSuggestion) -> String {
        var parts: [String] = []

        let unit = Self.normalizedText(suggestion.unit)
        if !unit.isEmpty {
            parts.append(unit)
        }

        let lowerLimit = Self.normalizedText(suggestion.lowerLimit)
        if !lowerLimit.isEmpty {
            parts.append("LI \(lowerLimit)")
        }

        let upperLimit = Self.normalizedText(suggestion.upperLimit)
        if !upperLimit.isEmpty {
            parts.append("LS \(upperLimit)")
        }

        return parts.joined(separator: "  •  ")
    }

    private var allRows: [EditableManualRow] {
        customRows + detectedRows
    }

    private var parameterCountsByKey: [String: Int] {
        var counts: [String: Int] = [:]

        for row in allRows {
            let key = Self.normalizedParameterKey(row.parameter)
            guard !key.isEmpty else { continue }
            counts[key, default: 0] += 1
        }

        return counts
    }

    private func filteredSuggestions(for query: String) -> [ManualParameterSuggestion] {
        let normalizedQuery = Self.normalizedParameterKey(query)
        guard !normalizedQuery.isEmpty else {
            return []
        }

        return parameterCatalogByKey.values
            .filter { suggestion in
                let key = Self.normalizedParameterKey(suggestion.parameter)
                return key.hasPrefix(normalizedQuery) || key.contains(normalizedQuery)
            }
            .sorted { left, right in
                let leftKey = Self.normalizedParameterKey(left.parameter)
                let rightKey = Self.normalizedParameterKey(right.parameter)
                let leftStarts = leftKey.hasPrefix(normalizedQuery)
                let rightStarts = rightKey.hasPrefix(normalizedQuery)

                if leftStarts != rightStarts {
                    return leftStarts
                }

                if left.parameter.count != right.parameter.count {
                    return left.parameter.count < right.parameter.count
                }

                return left.parameter.localizedCaseInsensitiveCompare(right.parameter) == .orderedAscending
            }
            .prefix(6)
            .map { $0 }
    }

    private func catalogSuggestion(for parameter: String) -> ManualParameterSuggestion? {
        parameterCatalogByKey[Self.normalizedParameterKey(parameter)]
    }

    private func syncCatalogSuggestionIfNeeded(
        for row: inout EditableManualRow,
        rowID: UUID
    ) {
        let suggestion = catalogSuggestion(for: row.parameter)
        let currentKey = Self.normalizedParameterKey(row.parameter)

        if let previous = autoAppliedSuggestionByRowID[rowID],
           previous.id != suggestion?.id || currentKey.isEmpty {
            clearIfAutoApplied(&row.unit, previous.unit)
            clearIfAutoApplied(&row.lowerLimit, previous.lowerLimit)
            clearIfAutoApplied(&row.upperLimit, previous.upperLimit)
            autoAppliedSuggestionByRowID.removeValue(forKey: rowID)
        }

        guard let suggestion, !currentKey.isEmpty else {
            return
        }

        applyCatalogSuggestion(suggestion, to: &row, rowID: rowID)
    }

    private func applyCatalogSuggestion(
        _ suggestion: ManualParameterSuggestion,
        to row: inout EditableManualRow,
        rowID: UUID
    ) {
        let unit = Self.normalizedText(suggestion.unit)
        let lowerLimit = Self.normalizedText(suggestion.lowerLimit)
        let upperLimit = Self.normalizedText(suggestion.upperLimit)

        if row.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            row.unit = unit
        }

        if row.lowerLimit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            row.lowerLimit = lowerLimit
        }

        if row.upperLimit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            row.upperLimit = upperLimit
        }

        autoAppliedSuggestionByRowID[rowID] = suggestion
    }

    private func clearIfAutoApplied(_ value: inout String, _ previous: String?) {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousValue = Self.normalizedText(previous)

        if !previousValue.isEmpty && trimmedValue == previousValue {
            value = ""
        }
    }

    private func row(
        for rowID: UUID,
        collection: RowCollection
    ) -> EditableManualRow? {
        switch collection {
        case .custom:
            return customRows.first(where: { $0.id == rowID })
        case .detected:
            return detectedRows.first(where: { $0.id == rowID })
        }
    }

    private func withRow(
        _ rowID: UUID,
        collection: RowCollection,
        mutate: (inout EditableManualRow) -> Void
    ) {
        switch collection {
        case .custom:
            guard let index = customRows.firstIndex(where: { $0.id == rowID }) else { return }
            mutate(&customRows[index])
        case .detected:
            guard let index = detectedRows.firstIndex(where: { $0.id == rowID }) else { return }
            mutate(&detectedRows[index])
        }
    }

    func saveManualResult() async -> SaveOutcome {
        errorMessage = nil

        let idToken: String
        do {
            idToken = try await environment.validIdToken()
        } catch {
            environment.logout()
            let message = APIError.unauthorized.localizedDescription
            errorMessage = message
            return .failure(message)
        }

        let payloadRows = (customRows + detectedRows)
            .map { $0.toRow() }
            .filter { !$0.parameter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard !payloadRows.isEmpty else {
            let message = "Agrega al menos un parametro para guardar."
            errorMessage = message
            return .failure(message)
        }

        let duplicateParameters = Dictionary(
            grouping: payloadRows,
            by: { Self.normalizedParameterKey($0.parameter) }
        )
        .filter { key, rows in
            !key.isEmpty && rows.count > 1
        }

        guard duplicateParameters.isEmpty else {
            let message = "Hay parametros duplicados en la lista. Corrigelos antes de guardar."
            errorMessage = message
            return .failure(message)
        }

        isSaving = true
        defer { isSaving = false }

        do {
            _ = try await environment.saveManualUseCase.execute(
                patientId: lookupResult.patient.patientId,
                resultId: lookupResult.result.resultId,
                rows: payloadRows,
                notes: "",
                source: "ios",
                idToken: idToken
            )

            return .success("Resultado guardado correctamente.")
        } catch let apiError as APIError {
            if case .unauthorized = apiError {
                environment.logout()
            }
            let message = apiError.localizedDescription
            errorMessage = message
            return .failure(message)
        } catch {
            let message = error.localizedDescription
            errorMessage = message
            return .failure(message)
        }
    }
}
