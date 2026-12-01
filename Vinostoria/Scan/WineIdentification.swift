import Foundation
import Vision

enum WineVintage: Hashable, Sendable {
    case unknown
    case year(Int)
    case nonVintage

    static let acceptedYears = 1800...2099

    static func parseEnteredYear(_ text: String) -> Int? {
        guard let year = Int(text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping),
              acceptedYears.contains(year) else { return nil }
        return year
    }

    init(catalogYear: Int?, isNonVintage: Bool) {
        if let catalogYear {
            self = .year(catalogYear)
        } else {
            self = isNonVintage ? .nonVintage : .unknown
        }
    }
}

struct WineLabelReading: Equatable, Sendable {
    let lines: [String]
    let vintage: Int?

    init(lines: [String]) {
        self.lines = Array(lines.lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter {
                $0.utf8.count <= 480 && $0.unicodeScalars.count <= 160
                    && !$0.utf8.contains(0) && $0.rangeOfCharacter(from: .alphanumerics) != nil
            }
            .prefix(32))
        let years = Set(self.lines.flatMap { line -> [Int] in
            let normalized = line.precomposedStringWithCompatibilityMapping
            guard normalized.wholeMatch(of: #/(?i)(?:en|depuis|since|est\.?|established|founded)\s+[0-9]{4}/#) == nil else {
                return []
            }
            return normalized
                .split { !$0.isASCII || !$0.isNumber }
                .compactMap { digits -> Int? in
                    guard digits.count == 4, let year = Int(digits), WineVintage.acceptedYears.contains(year) else { return nil }
                    return year
                }
        })
        vintage = years.count == 1 ? years.first : nil
    }

    var nameHints: [String] {
        var seen = Set<String>()
        return Array(lines.filter { line in
            line.rangeOfCharacter(from: .letters) != nil
                && line.precomposedStringWithCompatibilityMapping.wholeMatch(of: /[0-9]{4}\s*年?/) == nil
                && seen.insert(line).inserted
        }.prefix(3))
    }
}

struct WineLabelLookup: Encodable, Sendable {
    let reading: WineLabelReading
    let attemptID: UUID
    let ownerID: UUID

    private enum CodingKeys: String, CodingKey {
        case attemptID = "attempt_id"
        case lines = "label_lines"
        case vintage = "label_vintage"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(attemptID.uuidString.lowercased(), forKey: .attemptID)
        try container.encode(reading.lines, forKey: .lines)
        try container.encodeIfPresent(reading.vintage, forKey: .vintage)
    }
}

struct WineCatalogMatch: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let producer: String
    let wineName: String
    let vintage: Int?
    let region: String
    let isExact: Bool
    let cuveeID: UUID?
    let availableVintages: [AvailableWineVintage]?
    private let nonVintage: Bool?

    var wineVintage: WineVintage {
        WineVintage(catalogYear: vintage, isNonVintage: nonVintage == true)
    }

    init(
        id: UUID,
        producer: String,
        wineName: String,
        vintage: Int?,
        region: String,
        isExact: Bool,
        cuveeID: UUID? = nil,
        isNonVintage: Bool? = nil,
        availableVintages: [AvailableWineVintage]? = nil
    ) {
        self.id = id
        self.producer = producer
        self.wineName = wineName
        self.vintage = vintage
        self.region = region
        self.isExact = isExact
        self.cuveeID = cuveeID
        self.availableVintages = availableVintages
        nonVintage = isNonVintage
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case producer
        case wineName = "wine_name"
        case vintage
        case region
        case isExact = "is_exact"
        case cuveeID = "cuvee_id"
        case nonVintage = "is_non_vintage"
        case availableVintages = "available_vintages"
    }
}

struct AvailableWineVintage: Decodable, Equatable, Sendable {
    let id: UUID
    let vintage: Int?
    let region: String
    private let isNonVintage: Bool

    var wineVintage: WineVintage {
        WineVintage(catalogYear: vintage, isNonVintage: isNonVintage)
    }

    private enum CodingKeys: String, CodingKey {
        case id, vintage, region
        case isNonVintage = "is_non_vintage"
    }
}

struct WineIdentificationFallback: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case uncertain
        case unreadable
        case unavailable
    }

    let candidates: [WineCatalogMatch]
    let reading: WineLabelReading?
    let reason: Reason

    var manualDraft: ManualScanWineDraft {
        ManualScanWineDraft(vintage: reading?.vintage)
    }

    func vintageForConfirmation(from candidate: WineCatalogMatch) -> WineVintage? {
        if let year = reading?.vintage, candidate.wineVintage == .year(year) { return nil }
        return reading?.vintage.map(WineVintage.year) ?? .unknown
    }

    func confirm(_ vintage: WineVintage, for selected: WineCatalogMatch) -> ScannedWineIdentity {
        guard let cuveeID = selected.cuveeID else {
            return ScannedWineIdentity(wineName: selected.wineName, producer: selected.producer, region: nil,
                recordIdentity: .manual(wineName: selected.wineName, producer: selected.producer, vintage: vintage))
        }

        let exact: (id: UUID, region: String)?
        if vintage == .unknown {
            exact = nil
        } else if selected.wineVintage == vintage {
            exact = (selected.id, selected.region)
        } else if let variants = selected.availableVintages {
            exact = variants.first { $0.wineVintage == vintage }.map { ($0.id, $0.region) }
        } else {
            exact = candidates.first {
                $0.cuveeID == cuveeID && $0.wineVintage == vintage
            }.map { ($0.id, $0.region) }
        }
        return ScannedWineIdentity(
            wineName: selected.wineName,
            producer: selected.producer,
            region: exact?.region,
            recordIdentity: .catalog(cuveeID: cuveeID, wineID: exact?.id, vintage: vintage)
        )
    }
}

struct CandidateVintageDraft {
    static let wheelYears = 1950...2027

    var selection = 2026
    var otherYear: String?

    init(suggestedVintage: WineVintage = .unknown) {
        guard case .year(let year) = suggestedVintage else { return }
        if Self.wheelYears.contains(year) {
            selection = year
        } else if WineVintage.acceptedYears.contains(year) {
            otherYear = String(year)
        }
    }

    var confirmedYear: Int? {
        if let otherYear { return WineVintage.parseEnteredYear(otherYear) }
        return selection
    }
}

struct ManualScanWineDraft: Equatable {
    var wineName = ""
    var producer = ""
    var vintage: Int?
}

struct ManualScanWine: Equatable, Sendable {
    let wineName: String
    let producer: String
    let vintage: WineVintage

    init?(wineName: String, producer: String, vintageText: String, isNonVintage: Bool = false) {
        let name = wineName.trimmingCharacters(in: .whitespacesAndNewlines)
        let maker = producer.trimmingCharacters(in: .whitespacesAndNewlines)
        let year = vintageText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty, !maker.isEmpty else { return nil }
        self.wineName = name
        self.producer = maker

        if isNonVintage {
            vintage = .nonVintage
        } else if year.isEmpty {
            vintage = .unknown
        } else {
            guard let value = WineVintage.parseEnteredYear(year) else { return nil }
            vintage = .year(value)
        }
    }
}

enum ScannedWineRecordIdentity: Equatable, Sendable {
    case catalog(cuveeID: UUID, wineID: UUID?, vintage: WineVintage)
    case manual(wineName: String, producer: String, vintage: WineVintage)

    var vintage: WineVintage {
        switch self {
        case .catalog(_, _, let vintage), .manual(_, _, let vintage): vintage
        }
    }
}

struct ScannedWineIdentity: Equatable, Sendable {
    let wineName: String
    let producer: String
    let region: String?
    let recordIdentity: ScannedWineRecordIdentity

    var vintage: WineVintage { recordIdentity.vintage }

    static func catalog(_ match: WineCatalogMatch) -> Self {
        let vintage = match.wineVintage
        let identity: ScannedWineRecordIdentity
        if let cuveeID = match.cuveeID {
            identity = .catalog(cuveeID: cuveeID, wineID: vintage == .unknown ? nil : match.id, vintage: vintage)
        } else {
            identity = .manual(wineName: match.wineName, producer: match.producer, vintage: vintage)
        }
        return Self(wineName: match.wineName, producer: match.producer, region: match.region, recordIdentity: identity)
    }

    static func manual(_ wine: ManualScanWine) -> Self {
        Self(wineName: wine.wineName, producer: wine.producer, region: nil,
            recordIdentity: .manual(wineName: wine.wineName, producer: wine.producer, vintage: wine.vintage))
    }
}

enum WineIdentificationResult: Equatable, Sendable {
    case exact(WineCatalogMatch)
    case needsInput(WineIdentificationFallback)
}

struct WineIdentificationService: Sendable {
    var recognize: @Sendable (Data) async throws -> WineLabelReading = VisionWineLabelReader.recognize
    let lookup: @Sendable (WineLabelLookup) async throws -> [WineCatalogMatch]

    func identify(_ photo: ScanPhoto) async throws -> WineIdentificationResult {
        let reading: WineLabelReading
        do {
            try Task.checkCancellation()
            reading = try await recognize(photo.jpegData)
            try Task.checkCancellation()
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            return .needsInput(.init(candidates: [], reading: nil, reason: .unreadable))
        }

        guard !reading.lines.isEmpty else {
            return .needsInput(.init(candidates: [], reading: nil, reason: .unreadable))
        }

        do {
            let request = WineLabelLookup(reading: reading, attemptID: photo.id, ownerID: photo.ownerID)
            let matches = try await lookup(request)
            try Task.checkCancellation()
            let exact = matches.filter(\.isExact)
            if exact.count == 1, let match = exact.first, let vintage = reading.vintage, match.vintage == vintage {
                return .exact(match)
            }
            return .needsInput(.init(candidates: Array(matches.prefix(3)), reading: reading, reason: .uncertain))
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            return .needsInput(.init(candidates: [], reading: reading, reason: .unavailable))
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
