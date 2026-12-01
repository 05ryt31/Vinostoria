import Foundation

struct WineRecordTasting: Equatable, Sendable {
    static let noteLimit = 140

    let rating: WineRating
    let bodyWeight: Double?
    let mouthfeel: Double?
    let acidity: Double?
    let note: String?

    init?(rating: WineRating?, bodyWeight: Double?, mouthfeel: Double?, acidity: Double?, note: String) {
        guard let rating,
              [bodyWeight, mouthfeel, acidity].compactMap({ $0 }).allSatisfy({ (0...1).contains($0) }),
              note.unicodeScalars.count <= Self.noteLimit,
              !note.unicodeScalars.contains(where: Self.isInvalidNoteScalar) else { return nil }

        let trimmedNote = note.trimmingCharacters(in: .whitespaces)
        self.rating = rating
        self.bodyWeight = bodyWeight
        self.mouthfeel = mouthfeel
        self.acidity = acidity
        self.note = trimmedNote.isEmpty ? nil : trimmedNote
    }

    static func singleLineNote(_ text: String) -> String {
        var note = ""
        var remaining = noteLimit
        for character in text {
            let next: Character = character.unicodeScalars.contains(where: isInvalidNoteScalar) ? " " : character
            let length = next.unicodeScalars.count
            guard length <= remaining else { break }
            note.append(next)
            remaining -= length
        }
        return note
    }

    private static func isInvalidNoteScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value == 0 || CharacterSet.newlines.contains(scalar)
    }
}

struct WineRecordDay: Equatable, Sendable {
    let value: String

    init(at date: Date = .now, timeZone: TimeZone = .autoupdatingCurrent) {
        value = date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }
}

struct WineRecordRequest: Sendable {
    let photo: ScanPhoto
    let identity: ScannedWineRecordIdentity
    let storyID: UUID?
    let tasting: WineRecordTasting
    let day: WineRecordDay
    let attempt: Int
}

struct WineRecord: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let ownerID: UUID
    let photoPath: String
    let cuveeID: UUID?
    let wineID: UUID?
    let storyID: UUID?
    let manualWineName: String?
    let manualProducerName: String?
    let harvestYear: Int?
    let isNonVintage: Bool
    let stars: Int
    let bodyWeight: Double?
    let mouthfeel: Double?
    let acidity: Double?
    let note: String?
    let tastedOn: String

    enum CodingKeys: String, CodingKey {
        case id, stars, mouthfeel, acidity, note
        case ownerID = "user_id"
        case photoPath = "photo_path"
        case cuveeID = "cuvee_id"
        case wineID = "wine_id"
        case storyID = "story_id"
        case manualWineName = "manual_wine_name"
        case manualProducerName = "manual_producer_name"
        case harvestYear = "harvest_year"
        case isNonVintage = "is_non_vintage"
        case bodyWeight = "body_weight"
        case tastedOn = "tasted_on"
    }

    init?(request: WineRecordRequest, ownerID: UUID) {
        switch request.identity {
        case let .catalog(cuveeID, wineID, vintage):
            guard wineID == nil || vintage != .unknown else { return nil }
            self.cuveeID = cuveeID
            self.wineID = wineID
            manualWineName = nil
            manualProducerName = nil
        case let .manual(wineName, producer, _):
            let name = wineName.trimmingCharacters(in: .whitespacesAndNewlines)
            let maker = producer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !maker.isEmpty, !name.contains("\0"), !maker.contains("\0"),
                  request.storyID == nil else { return nil }
            cuveeID = nil
            wineID = nil
            manualWineName = name
            manualProducerName = maker
        }

        switch request.identity.vintage {
        case .year(let year):
            guard (1...9999).contains(year) else { return nil }
            harvestYear = year
            isNonVintage = false
        case .nonVintage:
            harvestYear = nil
            isNonVintage = true
        case .unknown:
            harvestYear = nil
            isNonVintage = false
        }

        id = request.photo.id
        self.ownerID = ownerID
        photoPath = BottlePhotoStorage.path(ownerID: ownerID, recordID: id)
        storyID = request.storyID
        stars = request.tasting.rating.rawValue
        bodyWeight = request.tasting.bodyWeight
        mouthfeel = request.tasting.mouthfeel
        acidity = request.tasting.acidity
        note = request.tasting.note
        tastedOn = request.day.value
    }
}
