import Supabase
import UIKit
import XCTest
@testable import Vinostoria

final class WineRecordTests: XCTestCase {
    func testStoryRecapUsesActualDiscoveriesAndKeepsDistinctSourcesInReadingOrder() throws {
        for count in [1, 3] {
            let cards = StoryTheme.allCases.reversed().map { theme -> [String: Any] in
                let source = theme == .glass ? "maker" : theme.rawValue
                var card: [String: Any] = [
                    "theme": theme.rawValue, "body": "本文",
                    "sources": [
                        "title": source, "publisher": theme == .grape ? "産地団体" : "生産者",
                        "url": "https://example.com/\(source)"
                    ]
                ]
                if theme.number <= count {
                    card["discovery_number"] = theme.number
                    card["discovery_text"] = "発見\(theme.number)"
                }
                if theme == .glass { card["tasting_focus"] = "香りに注目。" }
                return card
            }
            let data = try JSONSerialization.data(withJSONObject: [
                "id": UUID().uuidString, "wine_story_cards": cards
            ])
            let edition = try JSONDecoder().decode(WineStoryEdition.self, from: data)
            XCTAssertEqual(edition.discoveryTitle, "この1本の発見は\(count)つ")
            XCTAssertEqual(edition.discoveries.map(\.text), (1...count).map { "発見\($0)" })
            XCTAssertEqual(edition.tastingFocus, "香りに注目。")
            XCTAssertEqual(edition.sources.map(\.title), ["grape", "land", "maker"])
            XCTAssertEqual(edition.publisherNames, "産地団体 / 生産者")
        }
    }

    func testOriginLabelShowsCountryAndRegionOnceEach() throws {
        func detail(country: String?, region: String?) throws -> WineRecordDetail {
            var row: [String: Any] = [
                "id": "132844BC-18A7-4803-BDCD-6971E28CD9DA",
                "user_id": "0597957C-F486-4667-8980-5554964A5441",
                "photo_path": "bottle.jpg",
                "stars": 4,
                "is_non_vintage": false,
                "tasted_on": "2026-12-02",
                "producer": "造り手",
                "wine_name": "ワイン",
                "grapes": []
            ]
            row["country_name"] = country
            row["region_name"] = region
            return try JSONDecoder().decode(WineRecordDetail.self, from: JSONSerialization.data(withJSONObject: row))
        }

        XCTAssertEqual(try detail(country: "チリ", region: "チリ").originLabel, "チリ")
        XCTAssertEqual(try detail(country: "ニュージーランド", region: "ニュージーランド").originLabel, "ニュージーランド")
        XCTAssertEqual(try detail(country: "チリ", region: "セントラル・ヴァレー").originLabel, "チリ ・ セントラル・ヴァレー")
        XCTAssertEqual(try detail(country: "チリ", region: nil).originLabel, "チリ")
        XCTAssertEqual(try detail(country: nil, region: "ブルゴーニュ").originLabel, "ブルゴーニュ")
        XCTAssertNil(try detail(country: nil, region: nil).originLabel)
    }

    func testStarsAreRequiredAndAnUntouchedFormLeavesTheOptionalInputsEmpty() throws {
        XCTAssertNil(WineRecordTasting(rating: nil, bodyWeight: nil, mouthfeel: nil, acidity: nil, note: ""))
        let tasting = try XCTUnwrap(WineRecordTasting(
            rating: .three, bodyWeight: nil, mouthfeel: nil, acidity: nil, note: " "
        ))
        XCTAssertEqual(tasting.rating, .three)
        XCTAssertNil(tasting.bodyWeight)
        XCTAssertNil(tasting.mouthfeel)
        XCTAssertNil(tasting.acidity)
        XCTAssertNil(tasting.note)
    }

    func testTastingValuesAndPostgreSQLNoteLengthAreValidated() throws {
        let validNote = String(repeating: "e\u{301}", count: 70)
        let rating = WineRating.five
        let tasting = try XCTUnwrap(WineRecordTasting(
            rating: rating, bodyWeight: 0, mouthfeel: 0.25, acidity: 1, note: validNote
        ))
        XCTAssertEqual(tasting.note?.unicodeScalars.count, 140)
        XCTAssertNil(WineRecordTasting(rating: rating, bodyWeight: nil, mouthfeel: .nan, acidity: nil, note: ""))
        XCTAssertNil(WineRecordTasting(rating: rating, bodyWeight: nil, mouthfeel: nil, acidity: 1.001, note: ""))
        XCTAssertNil(WineRecordTasting(rating: rating, bodyWeight: nil, mouthfeel: nil, acidity: nil, note: validNote + "a"))
        XCTAssertNil(WineRecordTasting(rating: rating, bodyWeight: nil, mouthfeel: nil, acidity: nil, note: "a\u{2029}b"))
        XCTAssertNil(WineRecordTasting(rating: rating, bodyWeight: nil, mouthfeel: nil, acidity: nil, note: "a\0b"))
        XCTAssertEqual(WineRecordTasting.singleLineNote("軽い\r\n香り"), "軽い 香り")
        XCTAssertEqual(WineRecordTasting.singleLineNote(validNote + "a"), validNote)
    }

    func testTastedOnUsesTheLocalDayAcrossTheDateBoundary() throws {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T18:00:00Z"))
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let losAngeles = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))

        XCTAssertEqual(WineRecordDay(at: instant, timeZone: tokyo).value, "2026-12-01")
        XCTAssertEqual(WineRecordDay(at: instant, timeZone: losAngeles).value, "2026-11-30")
    }

    @MainActor
    func testRecordPreservesTheReportedYearWithoutInventingAnExactWine() async throws {
        let photo = try await makePhoto(ownerID: UUID())
        let cuveeID = UUID()
        let exactWineID = UUID()
        let editionID = UUID()
        let known = try makeRequest(photo: photo, identity: .catalog(cuveeID: cuveeID, wineID: exactWineID, vintage: .year(2020)), storyID: editionID)
        let unmatched = try makeRequest(photo: photo, identity: .catalog(cuveeID: cuveeID, wineID: nil, vintage: .year(2017)))
        let unknown = try makeRequest(photo: photo, identity: .catalog(cuveeID: cuveeID, wineID: nil, vintage: .unknown))
        let nonVintage = try makeRequest(photo: photo, identity: .manual(wineName: "一本", producer: "造り手", vintage: .nonVintage))

        let encoded = try XCTUnwrap(WineRecord(request: known, ownerID: photo.ownerID))
        XCTAssertEqual(encoded.cuveeID, cuveeID)
        XCTAssertEqual(encoded.wineID, exactWineID)
        XCTAssertEqual(encoded.storyID, editionID)
        XCTAssertEqual(encoded.harvestYear, 2020)
        let unlistedRecord = try XCTUnwrap(WineRecord(request: unmatched, ownerID: photo.ownerID))
        XCTAssertNil(unlistedRecord.wineID)
        XCTAssertEqual(unlistedRecord.harvestYear, 2017)
        let unknownRecord = try XCTUnwrap(WineRecord(request: unknown, ownerID: photo.ownerID))
        XCTAssertNil(unknownRecord.harvestYear)
        XCTAssertFalse(unknownRecord.isNonVintage)
        let nonVintageRecord = try XCTUnwrap(WineRecord(request: nonVintage, ownerID: photo.ownerID))
        XCTAssertNil(nonVintageRecord.harvestYear)
        XCTAssertTrue(nonVintageRecord.isNonVintage)
        XCTAssertEqual(nonVintageRecord.manualWineName, "一本")
    }

    @MainActor
    func testRetryReconcilesTheFirstRecordSavedAfterAnExplicitAccountSwitch() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let owner = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        await backend.setLinkedOwner(owner)
        await backend.failNextLink()
        let photo = try await makePhoto(ownerID: guest.id)
        let database = RecordTransport()
        let url = try XCTUnwrap(URL(string: "https://vinostoria.example/rest/v1"))
        let writer = WineRecordWriter(
            uploadPhoto: { photo, authorization in
                BottlePhotoStorage.path(ownerID: authorization.ownerID, recordID: photo.id)
            },
            connect: { ownerID in
                guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
                return PostgrestClient(configuration: .init(
                    url: url, headers: ["Authorization": "Bearer \(ownerID)"],
                    fetch: { try await database.fetch($0) }, retryEnabled: false
                ))
            },
            isCurrentOwner: { $0 == owner.id }
        )
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        let first = try makeRequest(photo: photo, rating: .four, bodyWeight: 0.25, note: "最初のメモ")
        let retry = try makeRequest(photo: photo, rating: .five, day: WineRecordDay(at: .distantFuture), attempt: 2)
        var saved: WineRecord?

        await gate.requestSave(draft: photo.saveDraft) { authorization in
            saved = try await writer.save(first, authorization: authorization)
        }
        let firstAppleIdentity = AppleIdentity(token: "first", nonce: "first", appleUserID: "member")
        let secondAppleIdentity = AppleIdentity(token: "second", nonce: "second", appleUserID: "member")
        let link = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(link.step, .linkApple)
        await gate.authorize(link, with: firstAppleIdentity)
        let confirmation = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(confirmation.step, .confirmExistingAccount)
        let beforeConfirmation = await database.records
        XCTAssertTrue(beforeConfirmation.isEmpty)
        gate.confirmExistingAccount(confirmation)
        let signIn = try XCTUnwrap(gate.prompt)
        await gate.authorize(signIn, with: secondAppleIdentity)
        XCTAssertEqual(gate.failure, .saveFailed)
        XCTAssertNil(saved)

        await gate.requestSave(draft: photo.saveDraft) { authorization in
            saved = try await writer.save(retry, authorization: authorization)
        }

        XCTAssertNil(gate.failure)
        let receipt = try XCTUnwrap(saved)
        XCTAssertEqual(receipt.id, photo.id)
        XCTAssertEqual(receipt.ownerID, owner.id)
        XCTAssertEqual(receipt.photoPath, BottlePhotoStorage.path(ownerID: owner.id, recordID: photo.id))
        XCTAssertEqual(receipt.stars, 5)
        XCTAssertEqual(receipt.tastedOn, first.day.value)
        XCTAssertNil(receipt.bodyWeight)
        XCTAssertNil(receipt.mouthfeel)
        XCTAssertNil(receipt.acidity)
        XCTAssertNil(receipt.note)
        let stored = await database.records
        XCTAssertEqual(Array(stored.values), [receipt])
    }

    @MainActor
    private func makePhoto(ownerID: UUID) async throws -> ScanPhoto {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 88)).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 88))
        }
        return try await ScanPhoto.prepare(image, ownerID: ownerID, mode: .bottle)
    }

    private func makeRequest(
        photo: ScanPhoto,
        identity: ScannedWineRecordIdentity = .manual(wineName: "一本", producer: "造り手", vintage: .unknown),
        storyID: UUID? = nil,
        rating: WineRating = .four,
        bodyWeight: Double? = nil,
        note: String = "",
        day: WineRecordDay = WineRecordDay(),
        attempt: Int = 1
    ) throws -> WineRecordRequest {
        let tasting = try XCTUnwrap(WineRecordTasting(
            rating: rating, bodyWeight: bodyWeight, mouthfeel: nil, acidity: nil, note: note
        ))
        return WineRecordRequest(
            photo: photo, identity: identity, storyID: storyID, tasting: tasting, day: day, attempt: attempt
        )
    }
}

private actor RecordTransport {
    private(set) var records: [UUID: WineRecord] = [:]
    private var hasLostRead = false

    private struct Payload: Decodable {
        let record_input: WineRecord
        let attempt_number: Int
    }

    func fetch(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let data: Data
        if request.httpMethod == "POST" {
            XCTAssertEqual(url.path, "/rest/v1/rpc/save_wine_record")
            let payload = try JSONDecoder().decode(Payload.self, from: XCTUnwrap(request.httpBody))
            let incoming = payload.record_input
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(incoming.ownerID)")
            guard let first = records[incoming.id] else {
                XCTAssertEqual(payload.attempt_number, 1)
                records[incoming.id] = incoming
                throw URLError(.networkConnectionLost)
            }
            XCTAssertEqual(payload.attempt_number, 2)
            let body = try JSONEncoder().encode(incoming)
            var row = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            row["tasted_on"] = first.tastedOn
            let retainedDate = try JSONSerialization.data(withJSONObject: row)
            let saved = try JSONDecoder().decode(WineRecord.self, from: retainedDate)
            records[saved.id] = saved
            data = try JSONEncoder().encode([saved])
        } else {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(url.path, "/rest/v1/wine_records")
            if !hasLostRead {
                hasLostRead = true
                throw URLError(.networkConnectionLost)
            }
            let record = try XCTUnwrap(records.values.first)
            let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertTrue(query.contains(URLQueryItem(name: "id", value: "eq.\(record.id.uuidString)")))
            XCTAssertTrue(query.contains(URLQueryItem(name: "user_id", value: "eq.\(record.ownerID.uuidString)")))
            data = try JSONEncoder().encode([record])
        }
        return (data, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }
}
