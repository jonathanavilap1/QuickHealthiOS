import Foundation

struct SessionToken: Codable, Equatable {
    let idToken: String
    let accessToken: String?
    let refreshToken: String?
    let expiresAt: Date?
}

struct PatientSummary: Decodable {
    let patientId: String
    let name: String
    let birthDate: String?
    let gender: String?
}

private func cleanedOptionalText(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private enum LegacyReferenceLimitParser {
    static func parse(_ reference: String?) -> (lowerLimit: String?, upperLimit: String?) {
        guard let reference = cleanedOptionalText(reference) else {
            return (nil, nil)
        }

        let normalized = reference
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            return (nil, nil)
        }

        let numbers = numericTokens(from: normalized)
        guard !numbers.isEmpty else {
            return (nil, nil)
        }

        if normalized.range(of: "<=|<|\\bhasta\\b", options: .regularExpression) != nil {
            return (nil, cleanedOptionalText(numbers[0]))
        }

        if normalized.range(of: ">=|>|\\bdesde\\b", options: .regularExpression) != nil {
            return (cleanedOptionalText(numbers[0]), nil)
        }

        if numbers.count >= 2 {
            return (cleanedOptionalText(numbers[0]), cleanedOptionalText(numbers[1]))
        }

        return (nil, nil)
    }

    private static func numericTokens(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "[-+]?(?:\\d+\\.\\d+|\\d+|\\.\\d+)") else {
            return []
        }

        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)

        return regex
            .matches(in: text, range: range)
            .compactMap { match in
                guard match.numberOfRanges > 0 else { return nil }
                return nsText.substring(with: match.range)
            }
    }
}

struct ManualResultRow: Codable, Hashable {
    var parameter: String
    var value: String
    var unit: String?
    var lowerLimit: String?
    var upperLimit: String?

    enum CodingKeys: String, CodingKey {
        case parameter
        case value
        case unit
        case lowerLimit
        case upperLimit
        case referenceValue
    }

    init(
        parameter: String,
        value: String,
        unit: String? = nil,
        lowerLimit: String? = nil,
        upperLimit: String? = nil
    ) {
        self.parameter = parameter
        self.value = value
        self.unit = unit
        self.lowerLimit = lowerLimit
        self.upperLimit = upperLimit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        parameter = try container.decode(String.self, forKey: .parameter)
        value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
        unit = cleanedOptionalText(try container.decodeIfPresent(String.self, forKey: .unit))

        let explicitLower = cleanedOptionalText(
            try container.decodeIfPresent(String.self, forKey: .lowerLimit)
        )
        let explicitUpper = cleanedOptionalText(
            try container.decodeIfPresent(String.self, forKey: .upperLimit)
        )
        let legacyLimits = LegacyReferenceLimitParser.parse(
            try container.decodeIfPresent(String.self, forKey: .referenceValue)
        )

        lowerLimit = explicitLower ?? legacyLimits.lowerLimit
        upperLimit = explicitUpper ?? legacyLimits.upperLimit
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(parameter, forKey: .parameter)
        try container.encode(value, forKey: .value)
        try container.encodeIfPresent(unit, forKey: .unit)
        try container.encodeIfPresent(lowerLimit, forKey: .lowerLimit)
        try container.encodeIfPresent(upperLimit, forKey: .upperLimit)
        // Do not encode referenceValue, as it is only handled for legacy decoding
    }

    var hasContent: Bool {
        !parameter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct StudyTemplateRow: Decodable {
    let parameter: String
    let unit: String?
    let lowerLimit: String?
    let upperLimit: String?
    let defaultValue: String?

    enum CodingKeys: String, CodingKey {
        case parameter
        case unit
        case lowerLimit
        case upperLimit
        case defaultValue
        case referenceValue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        parameter = try container.decode(String.self, forKey: .parameter)
        unit = cleanedOptionalText(try container.decodeIfPresent(String.self, forKey: .unit))
        defaultValue = cleanedOptionalText(
            try container.decodeIfPresent(String.self, forKey: .defaultValue)
        )

        let explicitLower = cleanedOptionalText(
            try container.decodeIfPresent(String.self, forKey: .lowerLimit)
        )
        let explicitUpper = cleanedOptionalText(
            try container.decodeIfPresent(String.self, forKey: .upperLimit)
        )
        let legacyLimits = LegacyReferenceLimitParser.parse(
            try container.decodeIfPresent(String.self, forKey: .referenceValue)
        )

        lowerLimit = explicitLower ?? legacyLimits.lowerLimit
        upperLimit = explicitUpper ?? legacyLimits.upperLimit
    }
}

struct ResultLookupSummary: Decodable {
    let resultId: String
    let resultFolio: String?
    let patientId: String
    let studyId: String?
    let studyName: String?
    let type: String?
    let hasPdf: Bool?
    let createdAt: String?
    let manualStatus: String?
    let manualRows: [ManualResultRow]
    let manualSource: String?
    let manualNotes: String?
    let manualUpdatedAt: String?
    let manualConfirmedAt: String?
}

struct ExamLookupResult: Decodable {
    let resolvedCode: String?
    let patient: PatientSummary
    let result: ResultLookupSummary
    let template: [StudyTemplateRow]
    let parameterCatalog: [ManualParameterSuggestion]?
}

struct ManualParameterSuggestion: Decodable, Hashable, Identifiable {
    let parameter: String
    let parameterKey: String?
    let unit: String?
    let lowerLimit: String?
    let upperLimit: String?

    var id: String {
        let fallbackKey = parameter
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
        return cleanedOptionalText(parameterKey) ?? fallbackKey
    }
}

struct PatientResultListItem: Decodable {
    let resultId: String
    let resultFolio: String?
    let studyId: String?
    let studyName: String?
    let createdAt: String
}

struct PatientResultsListResponse: Decodable {
    let results: [PatientResultListItem]
}

struct LabSettings: Decodable {
    let patientIdPrefix: String?
    let logoUrl: String?
    let labName: String?
}

struct PatientStudyListItem: Decodable {
    let assignmentId: String?
    let resultId: String?
    let studyId: String?
    let assignedAt: String?
}

struct PatientStudiesListResponse: Decodable {
    let studies: [PatientStudyListItem]
}

struct EditableManualRow: Identifiable, Hashable {
    let id: UUID
    var parameter: String
    var value: String
    var unit: String
    var lowerLimit: String
    var upperLimit: String
    var isTemplateBacked: Bool
    var isMetadataLocked: Bool

    init(
        id: UUID = UUID(),
        parameter: String,
        value: String,
        unit: String = "",
        lowerLimit: String = "",
        upperLimit: String = "",
        isTemplateBacked: Bool = false,
        isMetadataLocked: Bool = false
    ) {
        self.id = id
        self.parameter = parameter
        self.value = value
        self.unit = unit
        self.lowerLimit = lowerLimit
        self.upperLimit = upperLimit
        self.isTemplateBacked = isTemplateBacked
        self.isMetadataLocked = isMetadataLocked
    }

    init(
        from row: ManualResultRow,
        isTemplateBacked: Bool = false,
        isMetadataLocked: Bool = false
    ) {
        self.id = UUID()
        self.parameter = row.parameter
        self.value = row.value
        self.unit = row.unit ?? ""
        self.lowerLimit = row.lowerLimit ?? ""
        self.upperLimit = row.upperLimit ?? ""
        self.isTemplateBacked = isTemplateBacked
        self.isMetadataLocked = isMetadataLocked
    }

    func toRow() -> ManualResultRow {
        ManualResultRow(
            parameter: parameter.trimmingCharacters(in: .whitespacesAndNewlines),
            value: value.trimmingCharacters(in: .whitespacesAndNewlines),
            unit: unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : unit.trimmingCharacters(in: .whitespacesAndNewlines),
            lowerLimit: lowerLimit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : lowerLimit.trimmingCharacters(in: .whitespacesAndNewlines),
            upperLimit: upperLimit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : upperLimit.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var isValid: Bool {
        !parameter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct ManualSaveResponse: Decodable {
    let message: String
}
