import Foundation
import UIKit
import Vision
import CoreImage

protocol OCRServicing {
    func extractRows(from images: [UIImage]) async throws -> [ManualResultRow]
}

final class OCRService: OCRServicing {
    private let ciContext = CIContext(options: nil)

    private let knownParameterPattern = try! NSRegularExpression(
        pattern: "\\b(WBC|RBC|HGB|HCT|MCV|MCHC|MCH|PLT|RDW[- ]?SD|RDW[- ]?CV|MPV|NEUT#|LYMPH#|MONO#|EO#|BASO#|NEUT%|LYMPH%|MONO%|EO%|BASO%)\\b",
        options: [.caseInsensitive]
    )

    private let numericPattern = try! NSRegularExpression(
        pattern: "[<>]?-?\\d+(?:[\\.,]\\d+)?",
        options: []
    )

    private let genericLinePattern = try! NSRegularExpression(
        pattern: "^([A-Z][A-Z0-9#%\\-]{1,24})\\s+([<>]?-?\\d+(?:[\\.,]\\d+)?)(?:\\s+([A-Z0-9^/%\\.\\-]+))?.*$",
        options: [.caseInsensitive]
    )

    private let unitPattern = try! NSRegularExpression(
        pattern: "(10\\s*[\\^A]\\s*\\d+\\s*/\\s*[A-Z]+|[A-Z]+\\s*/\\s*[A-Z]+|%)",
        options: [.caseInsensitive]
    )

    private let ocrCustomWords: [String] = [
        "WBC", "RBC", "HGB", "HCT", "MCV", "MCH", "MCHC", "PLT", "RDW-SD", "RDW-CV", "MPV",
        "NEUT#", "LYMPH#", "MONO#", "EO#", "BASO#", "NEUT%", "LYMPH%", "MONO%", "EO%", "BASO%",
        "10^3/uL", "10^6/uL", "g/dL", "fL", "pg"
    ]

    private let skipParameterTokens: Set<String> = [
        "PARAM", "RESULT", "UNID", "PRINCIPAL", "GRAFICO", "ACUMULADO", "ALARMAS", "SERVICIO", "NO"
    ]

    func extractRows(from images: [UIImage]) async throws -> [ManualResultRow] {
        var collectedLines: [String] = []

        for image in images {
            let imageLines = try await recognizeLines(in: image)
            collectedLines.append(contentsOf: imageLines)
        }

        return parseRows(from: collectedLines)
    }

    private func recognizeLines(in image: UIImage) async throws -> [String] {
        guard let baseImage = normalizedCGImage(from: image) else {
            throw APIError.validation("No se pudo leer la imagen para OCR")
        }

        var allLines: [String] = []
        let variants = buildImageVariants(from: baseImage)

        for variant in variants {
            let crops = buildImageCrops(from: variant)
            for crop in crops {
                let ocrImage = upscaleImageIfNeeded(crop) ?? crop
                let lines = try await recognizeText(in: ocrImage)
                allLines.append(contentsOf: lines)
            }
        }

        return deduplicateLines(allLines)
    }

    private func recognizeText(in cgImage: CGImage) async throws -> [String] {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: APIError.network(error.localizedDescription))
                    return
                }

                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                var lines: [String] = []

                for observation in observations {
                    let candidates = observation.topCandidates(3)
                    for candidate in candidates where candidate.confidence >= 0.25 {
                        let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        if text.count >= 2 {
                            lines.append(text)
                        }
                    }
                }

                continuation.resume(returning: lines)
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.005
            request.recognitionLanguages = ["es-MX", "en-US"]
            request.customWords = ocrCustomWords

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: APIError.network(error.localizedDescription))
            }
        }
    }

    private func parseRows(from lines: [String]) -> [ManualResultRow] {
        var byParameter: [String: ManualResultRow] = [:]

        for line in lines {
            let cleaned = sanitizeLine(line)
            guard cleaned.count >= 4 else { continue }

            let parsedRow = parseKnownParameterRow(from: cleaned) ?? parseGenericRow(from: cleaned)
            guard let row = parsedRow else { continue }

            let parameterKey = row.parameter.uppercased()
            if let existing = byParameter[parameterKey] {
                if qualityScore(for: row) > qualityScore(for: existing) {
                    byParameter[parameterKey] = row
                }
            } else {
                byParameter[parameterKey] = row
            }
        }

        let strictRows = Array(byParameter.values)
            .sorted { $0.parameter < $1.parameter }

        if !strictRows.isEmpty {
            return strictRows
        }

        return parseLooseRows(from: lines)
    }

    private func parseLooseRows(from lines: [String]) -> [ManualResultRow] {
        var byParameter: [String: ManualResultRow] = [:]

        for line in lines {
            let cleaned = sanitizeLine(line)
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            guard let parameterMatch = knownParameterPattern.firstMatch(in: cleaned, options: [], range: range),
                  let parameterRange = Range(parameterMatch.range(at: 1), in: cleaned) else {
                continue
            }

            let parameter = canonicalizeParameter(String(cleaned[parameterRange]))
            let afterParameter = String(cleaned[parameterRange.upperBound...])

            let valueRange = NSRange(afterParameter.startIndex..<afterParameter.endIndex, in: afterParameter)
            guard let valueMatch = numericPattern.firstMatch(in: afterParameter, options: [], range: valueRange),
                  let resolvedValueRange = Range(valueMatch.range(at: 0), in: afterParameter) else {
                continue
            }

            let value = normalizeNumericToken(String(afterParameter[resolvedValueRange]))
            guard !value.isEmpty else { continue }

            let unitTail = String(afterParameter[resolvedValueRange.upperBound...])
            let unit = extractUnit(from: unitTail)

            byParameter[parameter] = ManualResultRow(
                parameter: parameter,
                value: value,
                unit: unit,
                lowerLimit: nil,
                upperLimit: nil
            )
        }

        return Array(byParameter.values)
            .sorted { $0.parameter < $1.parameter }
    }

    private func parseKnownParameterRow(from line: String) -> ManualResultRow? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let parameterMatch = knownParameterPattern.firstMatch(in: line, options: [], range: range),
              let parameterRange = Range(parameterMatch.range(at: 1), in: line) else {
            return nil
        }

        let rawParameter = String(line[parameterRange])
        let parameter = canonicalizeParameter(rawParameter)

        guard let afterParameterRange = Range(parameterMatch.range(at: 0), in: line) else {
            return nil
        }
        let tail = String(line[afterParameterRange.upperBound...])
        let tailRange = NSRange(tail.startIndex..<tail.endIndex, in: tail)
        guard let valueMatch = numericPattern.firstMatch(in: tail, options: [], range: tailRange),
              let valueRange = Range(valueMatch.range(at: 0), in: tail) else {
            return nil
        }

        let value = normalizeNumericToken(String(tail[valueRange]))
        guard !value.isEmpty else { return nil }

        let unitTail = String(tail[valueRange.upperBound...])
        let unit = extractUnit(from: unitTail)

        return ManualResultRow(
            parameter: parameter,
            value: value,
            unit: unit,
            lowerLimit: nil,
            upperLimit: nil
        )
    }

    private func parseGenericRow(from line: String) -> ManualResultRow? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = genericLinePattern.firstMatch(in: line, options: [], range: range),
              let parameterRange = Range(match.range(at: 1), in: line),
              let valueRange = Range(match.range(at: 2), in: line) else {
            return nil
        }

        let rawParameter = String(line[parameterRange]).uppercased()
        let parameter = canonicalizeParameter(rawParameter)
        if skipParameterTokens.contains(parameter) {
            return nil
        }

        let value = normalizeNumericToken(String(line[valueRange]))
        guard !value.isEmpty else { return nil }

        var unit: String?
        if let unitRange = Range(match.range(at: 3), in: line) {
            unit = normalizeUnitToken(String(line[unitRange]))
        }

        return ManualResultRow(
            parameter: parameter,
            value: value,
            unit: unit,
            lowerLimit: nil,
            upperLimit: nil
        )
    }

    private func sanitizeLine(_ line: String) -> String {
        line
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "[|]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizeNumericToken(_ raw: String) -> String {
        var token = raw
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: ":", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " [](){}"))

        let range = NSRange(token.startIndex..<token.endIndex, in: token)
        guard let match = numericPattern.firstMatch(in: token, options: [], range: range),
              let valueRange = Range(match.range(at: 0), in: token) else {
            return ""
        }

        token = String(token[valueRange])
        return token
    }

    private func extractUnit(from tail: String) -> String? {
        let cleanedTail = sanitizeLine(tail)
        guard !cleanedTail.isEmpty else { return nil }

        let range = NSRange(cleanedTail.startIndex..<cleanedTail.endIndex, in: cleanedTail)
        guard let match = unitPattern.firstMatch(in: cleanedTail, options: [], range: range),
              let unitRange = Range(match.range(at: 0), in: cleanedTail) else {
            return nil
        }

        return normalizeUnitToken(String(cleanedTail[unitRange]))
    }

    private func normalizeUnitToken(_ raw: String) -> String? {
        var token = raw
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "*,:;"))

        token = token
            .replacingOccurrences(of: "10A", with: "10^")
            .replacingOccurrences(of: "A/", with: "^/")
            .replacingOccurrences(of: "0/UL", with: "0/U L")
            .replacingOccurrences(of: "U L", with: "UL")

        guard !token.isEmpty else { return nil }
        return token
    }

    private func canonicalizeParameter(_ raw: String) -> String {
        let normalized = raw
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")

        switch normalized {
        case "RDWSD", "RDW-SD":
            return "RDW-SD"
        case "RDWCV", "RDW-CV":
            return "RDW-CV"
        default:
            return normalized
        }
    }

    private func qualityScore(for row: ManualResultRow) -> Int {
        var score = row.value.count
        if row.value.contains(".") {
            score += 5
        }
        if let unit = row.unit, !unit.isEmpty {
            score += 8
        }
        return score
    }

    private func deduplicateLines(_ lines: [String]) -> [String] {
        var unique: [String] = []
        var seen = Set<String>()

        for line in lines {
            let cleaned = sanitizeLine(line)
            guard cleaned.count >= 2 else { continue }
            let key = cleaned.uppercased()
            if seen.insert(key).inserted {
                unique.append(cleaned)
            }
        }

        return unique
    }

    private func normalizedCGImage(from image: UIImage) -> CGImage? {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return normalized.cgImage
    }

    private func buildImageVariants(from cgImage: CGImage) -> [CGImage] {
        var variants: [CGImage] = [cgImage]
        if let enhanced = enhanceImageForOCR(cgImage) {
            variants.append(enhanced)
        }
        return variants
    }

    private func enhanceImageForOCR(_ cgImage: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cgImage)

        guard let colorControls = CIFilter(name: "CIColorControls") else {
            return nil
        }
        colorControls.setValue(input, forKey: kCIInputImageKey)
        colorControls.setValue(0.0, forKey: kCIInputSaturationKey)
        colorControls.setValue(1.35, forKey: kCIInputContrastKey)
        colorControls.setValue(0.02, forKey: kCIInputBrightnessKey)

        guard let contrastOutput = colorControls.outputImage,
              let sharpen = CIFilter(name: "CISharpenLuminance") else {
            return nil
        }

        sharpen.setValue(contrastOutput, forKey: kCIInputImageKey)
        sharpen.setValue(0.55, forKey: kCIInputSharpnessKey)

        guard let outputImage = sharpen.outputImage else {
            return nil
        }

        return ciContext.createCGImage(outputImage, from: outputImage.extent)
    }

    private func buildImageCrops(from cgImage: CGImage) -> [CGImage] {
        var crops: [CGImage] = [cgImage]

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let columns = max(width, height) > 1400 ? 3 : 2
        let rows = max(width, height) > 1400 ? 3 : 2
        let overlap: CGFloat = 0.16

        let tileWidth = width / CGFloat(columns)
        let tileHeight = height / CGFloat(rows)

        for row in 0..<rows {
            for column in 0..<columns {
                var x = CGFloat(column) * tileWidth
                var y = CGFloat(row) * tileHeight
                var w = tileWidth
                var h = tileHeight

                x = max(0, x - tileWidth * overlap)
                y = max(0, y - tileHeight * overlap)
                w = min(width - x, tileWidth * (1 + overlap * 2))
                h = min(height - y, tileHeight * (1 + overlap * 2))

                let rect = CGRect(x: x, y: y, width: w, height: h).integral
                if let crop = cgImage.cropping(to: rect) {
                    crops.append(crop)
                }
            }
        }

        return crops
    }

    private func upscaleImageIfNeeded(_ cgImage: CGImage) -> CGImage? {
        let maxSide = max(cgImage.width, cgImage.height)
        let scaleFactor: CGFloat

        if maxSide < 900 {
            scaleFactor = 2.0
        } else if maxSide < 1500 {
            scaleFactor = 1.5
        } else {
            return cgImage
        }

        let targetSize = CGSize(
            width: CGFloat(cgImage.width) * scaleFactor,
            height: CGFloat(cgImage.height) * scaleFactor
        )

        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let image = renderer.image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: targetSize))
        }

        return image.cgImage
    }
}
