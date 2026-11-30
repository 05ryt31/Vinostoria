import Foundation
import Vision

struct WineLabelReading: Encodable, Equatable, Sendable {
    let lines: [String]
    let vintage: Int?

    private enum CodingKeys: String, CodingKey {
        case lines = "label_lines"
        case vintage = "label_vintage"
    }

    init(lines: [String]) {
        self.lines = Array(lines.lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter {
                $0.utf8.count <= 480 && $0.unicodeScalars.count <= 160
                    && !$0.utf8.contains(0) && $0.rangeOfCharacter(from: .alphanumerics) != nil
            }
            .prefix(32))
        let years = Set(self.lines.flatMap { line in
            line.precomposedStringWithCompatibilityMapping
                .split { !$0.isASCII || !$0.isNumber }
                .compactMap { digits -> Int? in
                    guard digits.count == 4, let year = Int(digits), (1800...2099).contains(year) else { return nil }
                    return year
                }
        })
        vintage = years.count == 1 ? years.first : nil
    }
}

struct WineCatalogMatch: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let producer: String
    let wineName: String
    let vintage: Int?
    let region: String
    let isExact: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case producer
        case wineName = "wine_name"
        case vintage
        case region
        case isExact = "is_exact"
    }
}

struct WineIdentificationFallback: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case uncertain
        case unreadable
        case unavailable
    }

    let candidates: [WineCatalogMatch]
    let vintage: Int?
    let reason: Reason
}

enum WineIdentificationResult: Equatable, Sendable {
    case exact(WineCatalogMatch)
    case needsInput(WineIdentificationFallback)
}

struct WineIdentificationService: Sendable {
    var recognize: @Sendable (Data) async throws -> WineLabelReading = VisionWineLabelReader.recognize
    let lookup: @Sendable (WineLabelReading, UUID) async throws -> [WineCatalogMatch]

    func identify(_ photo: ScanPhoto) async throws -> WineIdentificationResult {
        let reading: WineLabelReading
        do {
            try Task.checkCancellation()
            reading = try await recognize(photo.jpegData)
            try Task.checkCancellation()
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            return .needsInput(.init(candidates: [], vintage: nil, reason: .unreadable))
        }

        guard !reading.lines.isEmpty else {
            return .needsInput(.init(candidates: [], vintage: nil, reason: .unreadable))
        }

        do {
            let matches = try await lookup(reading, photo.ownerID)
            try Task.checkCancellation()
            let exact = matches.filter(\.isExact)
            if exact.count == 1, let match = exact.first {
                return .exact(match)
            }
            return .needsInput(.init(candidates: Array(matches.prefix(3)), vintage: reading.vintage, reason: .uncertain))
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            return .needsInput(.init(candidates: [], vintage: reading.vintage, reason: .unavailable))
        }
    }
}

enum VisionWineLabelReader {
    static func recognize(_ data: Data) async throws -> WineLabelReading {
        try Task.checkCancellation()
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = false
        let observations = try await request.perform(on: data, orientation: .up)
        try Task.checkCancellation()
        let lines = observations.sorted { left, right in
            let first = left.boundingBox.cgRect
            let second = right.boundingBox.cgRect
            if first.midY == second.midY {
                return first.minX < second.minX
            }
            return first.midY > second.midY
        }.compactMap { $0.topCandidates(1).first?.string }
        return WineLabelReading(lines: lines)
    }
}
