import CoreImage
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
    var visualDistances: @Sendable (ScanPhoto, [WineCatalogMatch]) async -> [UUID: Double] = { _, _ in [:] }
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
            let candidates = Array(matches.prefix(3))
            if candidates.count > 1, exact.isEmpty {
                let distances = await visualDistances(photo, candidates)
                try Task.checkCancellation()
                return .needsInput(.init(
                    candidates: WineImageCandidateRanking.ranked(candidates, distances: distances),
                    reading: reading,
                    reason: .uncertain
                ))
            }
            return .needsInput(.init(candidates: candidates, reading: reading, reason: .uncertain))
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            return .needsInput(.init(candidates: [], reading: reading, reason: .unavailable))
        }
    }
}

enum WineImageCandidateRanking {
    static func ranked(_ candidates: [WineCatalogMatch], distances: [UUID: Double]) -> [WineCatalogMatch] {
        let scored = candidates.enumerated().compactMap { index, candidate -> (index: Int, distance: Double)? in
            guard let distance = distances[candidate.id], distance.isFinite, distance >= 0 else { return nil }
            return (index, distance)
        }
        let sorted = scored.sorted {
            $0.distance == $1.distance ? $0.index < $1.index : $0.distance < $1.distance
        }
        var result = candidates
        for (slot, match) in zip(scored, sorted) {
            result[slot.index] = candidates[match.index]
        }
        return result
    }
}

struct WineCandidatePhotoComparison: Sendable {
    let loadPhoto: @Sendable (UUID, UUID) async throws -> Data
    private static let imageContext = CIContext(options: [.cacheIntermediates: false])

    func distances(for photo: ScanPhoto, candidates: [WineCatalogMatch]) async -> [UUID: Double] {
        guard photo.mode == .bottle, candidates.compactMap(\.cuveeID).count > 1 else { return [:] }

        let (results, continuation) = AsyncStream<[UUID: Double]>.makeStream()
        let comparison = Task {
            let distances = await compare(photo, candidates: candidates)
            continuation.yield(distances)
            continuation.finish()
        }
        // Stop waiting for photos even if a download is shared with another screen.
        let deadline = Task {
            do {
                try await Task.sleep(for: .milliseconds(1_000))
                continuation.finish()
            } catch {}
        }
        continuation.onTermination = { _ in
            comparison.cancel()
            deadline.cancel()
        }

        for await distances in results { return distances }
        return [:]
    }

    private func compare(_ photo: ScanPhoto, candidates: [WineCatalogMatch]) async -> [UUID: Double] {
        let handler = ImageRequestHandler(photo.jpegData, orientation: .up)
        guard let mask = try? await handler.perform(GenerateForegroundInstanceMaskRequest()),
              mask.allInstances.count == 1,
              let pixels = try? mask.generateMaskedImage(
                  for: mask.allInstances, imageFrom: handler, croppedToInstancesExtent: true
              ),
              let reference = try? await Self.featurePrint(CIImage(cvPixelBuffer: pixels)),
              !Task.isCancelled else { return [:] }

        return await withTaskGroup(of: (UUID, Double)?.self) { group in
            for candidate in candidates {
                guard let cuveeID = candidate.cuveeID else { continue }
                group.addTask {
                    guard let data = try? await loadPhoto(cuveeID, photo.ownerID),
                          !Task.isCancelled,
                          let image = CIImage(data: data),
                          let features = try? await Self.featurePrint(image),
                          let distance = try? reference.distance(to: features) else { return nil }
                    return (candidate.id, distance)
                }
            }
            var distances: [UUID: Double] = [:]
            for await result in group {
                if let (id, distance) = result { distances[id] = distance }
            }
            return distances
        }
    }

    private static func featurePrint(_ image: CIImage) async throws -> FeaturePrintObservation {
        var request = GenerateImageFeaturePrintRequest(.revision2)
        request.cropAndScaleAction = .scaleToFit
        let bottle = croppedToVisiblePixels(image)
        let whiteBackground = CIImage(color: .white).cropped(to: bottle.extent)
        return try await request.perform(on: bottle.composited(over: whiteBackground), orientation: .up)
    }

    private static func croppedToVisiblePixels(_ image: CIImage) -> CIImage {
        let extent = image.extent
        let longEdge = max(extent.width, extent.height)
        guard longEdge.isFinite, longEdge > 0 else { return image }
        let scale = min(1, 256 / longEdge)
        let preview = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let bounds = preview.extent.integral
        let width = Int(bounds.width)
        let height = Int(bounds.height)
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * height)
        pixels.withUnsafeMutableBytes { buffer in
            guard let address = buffer.baseAddress else { return }
            imageContext.render(preview, toBitmap: address, rowBytes: rowBytes,
                bounds: bounds, format: .RGBA8, colorSpace: nil)
        }
        var left = width
        var right = -1
        var bottom = height
        var top = -1
        for row in 0..<height {
            for column in 0..<width where pixels[row * rowBytes + column * 4 + 3] >= 64 {
                left = min(left, column)
                right = max(right, column)
                bottom = min(bottom, row)
                top = max(top, row)
            }
        }
        guard right >= left, top >= bottom else { return preview }
        return preview.cropped(to: CGRect(x: bounds.minX + Double(left), y: bounds.minY + Double(bottom),
            width: Double(right - left + 1), height: Double(top - bottom + 1)))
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
