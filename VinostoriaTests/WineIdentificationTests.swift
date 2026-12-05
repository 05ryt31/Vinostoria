import Foundation
import UIKit
import XCTest
@testable import Vinostoria

@MainActor
final class WineIdentificationTests: XCTestCase {
    func testOCRReadsPreparedLabelAndYear() async throws {
        let photo = try await labeledPhoto()
        let result = try await VisionWineLabelReader.recognize(photo.jpegData)

        XCTAssertTrue(result.lines.contains { $0.localizedCaseInsensitiveContains("LOUIS JADOT") })
        XCTAssertEqual(result.vintage, 2021)
    }

    func testReadingBoundsThePayloadAndRecognizesOnlyOnePlausibleYear() throws {
        let longLine = String(repeating: "A", count: 161)
        let invalidLine = "one\0two"
        let reading = WineLabelReading(lines: [longLine, "  ", invalidLine, "　２０２１　", "750 mL", "20215"]
            + (0..<40).map { "Line \($0)" })

        XCTAssertEqual(reading.lines.count, 32)
        XCTAssertEqual(reading.lines.first, "２０２１")
        XCTAssertEqual(reading.vintage, 2021)
        XCTAssertNil(WineLabelReading(lines: ["2018", "2020"]).vintage)
        XCTAssertNil(WineLabelReading(lines: ["1799"]).vintage)
        XCTAssertEqual(WineLabelReading(lines: ["1800"]).vintage, 1800)
        XCTAssertEqual(WineLabelReading(lines: ["2099"]).vintage, 2099)
        XCTAssertNil(WineLabelReading(lines: ["2100", "750"]).vintage)

        let request = WineLabelLookup(reading: reading, attemptID: UUID(), ownerID: UUID())
        let encoded = try JSONEncoder().encode(request)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["attempt_id", "label_lines", "label_vintage"])
        XCTAssertEqual(payload["attempt_id"] as? String, request.attemptID.uuidString.lowercased())
        XCTAssertEqual(payload["label_lines"] as? [String], reading.lines)
        XCTAssertEqual(payload["label_vintage"] as? Int, 2021)
    }

    func testEstablishmentYearIsNotUsedAsTheHarvestYear() {
        let label = ["LOUIS JADOT", "EN 1809", "COUVENT DES JACOBINS", "BOURGOGNE"]
        let yearMissing = WineLabelReading(lines: label)
        XCTAssertNil(yearMissing.vintage)
        XCTAssertEqual(yearMissing.lines, label)
        XCTAssertEqual(WineLabelReading(lines: label + ["2023"]).vintage, 2023)
        XCTAssertEqual(WineLabelReading(lines: ["Depuis 1870", "２０２２年"]).vintage, 2022)
    }

    func testExactResultUsesTheCapturedPhotoOwnerAndSameAttemptOnRetry() async throws {
        let photo = try await labeledPhoto()
        let wine = WineCatalogMatch(id: UUID(), producer: "Louis Jadot", wineName: "Couvent des Jacobins",
            vintage: 2021, region: "Bourgogne", isExact: true)
        let service = WineIdentificationService(recognize: { data in
            XCTAssertEqual(data, photo.jpegData)
            return .init(lines: ["LOUIS JADOT", "2021"])
        }) { request in
            XCTAssertEqual(request.ownerID, photo.ownerID)
            XCTAssertEqual(request.attemptID, photo.id)
            XCTAssertEqual(request.reading.vintage, 2021)
            return [wine]
        }

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .exact(wine))
        let retry = try await service.identify(photo)
        XCTAssertEqual(retry, result)
    }

    func testUnreadablePhotoSkipsLookup() async throws {
        let photo = try await labeledPhoto()
        let service = WineIdentificationService(recognize: { _ in .init(lines: []) }) { _ in
            XCTFail("No label text should make a network request.")
            return []
        }

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .needsInput(.init(candidates: [], reading: nil, reason: .unreadable)))
    }

    func testLookupFailureAndAmbiguityPreserveTheRecognizedVintage() async throws {
        let photo = try await labeledPhoto()
        let reading = WineLabelReading(lines: ["2021", "LOUIS JADOT"])
        let recognized: @Sendable (Data) async throws -> WineLabelReading = { _ in reading }
        let candidates = (0..<4).map { index in
            WineCatalogMatch(id: UUID(), producer: "生産者", wineName: "候補 \(index)",
                vintage: 2021, region: "産地", isExact: index < 2)
        }
        let uncertain = WineIdentificationService(recognize: recognized) { _ in candidates }
        let offline = WineIdentificationService(recognize: recognized) { _ in throw URLError(.notConnectedToInternet) }

        let uncertainResult = try await uncertain.identify(photo)
        let offlineResult = try await offline.identify(photo)
        XCTAssertEqual(uncertainResult, .needsInput(.init(candidates: Array(candidates.prefix(3)), reading: reading, reason: .uncertain)))
        XCTAssertEqual(offlineResult, .needsInput(.init(candidates: [], reading: reading, reason: .unavailable)))
    }

    func testVisualEvidenceReordersOnlyCandidatesWithComparablePhotos() async throws {
        let photo = try await labeledPhoto()
        let candidates = (0..<3).map { index in
            WineCatalogMatch(id: UUID(), producer: "生産者", wineName: "候補 \(index)",
                vintage: nil, region: "産地", isExact: false, cuveeID: UUID())
        }
        let reading = WineLabelReading(lines: ["生産者"])
        let service = WineIdentificationService(
            recognize: { _ in reading },
            visualDistances: { captured, available in
                XCTAssertEqual(captured.id, photo.id)
                XCTAssertEqual(available, candidates)
                return [candidates[0].id: 0.8, candidates[2].id: 0.3]
            },
            lookup: { _ in candidates }
        )

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .needsInput(.init(
            candidates: [candidates[2], candidates[1], candidates[0]], reading: reading, reason: .uncertain
        )))
    }

    func testMissingOrEqualVisualEvidencePreservesOCRRank() {
        let candidates = (0..<3).map { index in
            WineCatalogMatch(id: UUID(), producer: "生産者", wineName: "候補 \(index)",
                vintage: nil, region: "産地", isExact: false, cuveeID: UUID())
        }
        XCTAssertEqual(WineImageCandidateRanking.ranked(candidates, distances: [candidates[1].id: 0.1]),
            candidates)
        XCTAssertEqual(WineImageCandidateRanking.ranked(candidates, distances: [
            candidates[0].id: 0.5, candidates[1].id: .infinity, candidates[2].id: 0.5
        ]), candidates)
    }

    func testExactOCRResultSkipsVisualComparison() async throws {
        let photo = try await labeledPhoto()
        let wine = WineCatalogMatch(id: UUID(), producer: "Louis Jadot", wineName: "Couvent des Jacobins",
            vintage: 2021, region: "Bourgogne", isExact: true, cuveeID: UUID())
        let service = WineIdentificationService(
            recognize: { _ in .init(lines: ["LOUIS JADOT", "2021"]) },
            visualDistances: { _, _ in
                XCTFail("An exact OCR result should not need image downloads.")
                return [:]
            },
            lookup: { _ in [wine] }
        )

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .exact(wine))
    }

    func testCancellationIsNotARequestForManualInput() async throws {
        let photo = try await labeledPhoto()
        let service = WineIdentificationService(recognize: { _ in throw CancellationError() }) { _ in
            XCTFail("Cancelled text recognition should not start a lookup.")
            return []
        }
        do {
            _ = try await service.identify(photo)
            XCTFail("Cancellation should propagate to the dismissed scan.")
        } catch is CancellationError {}
    }

    func testDifferentVintageRequiresConfirmationWithTheRecognizedYear() async throws {
        let photo = try await labeledPhoto()
        let reading = WineLabelReading(lines: ["LOUIS JADOT", "2022"])
        let cuveeID = UUID()
        let candidate = WineCatalogMatch(id: UUID(), producer: "Louis Jadot", wineName: "Couvent des Jacobins",
            vintage: 2021, region: "Bourgogne", isExact: true, cuveeID: cuveeID)
        let service = WineIdentificationService(recognize: { _ in reading }) { _ in [candidate] }

        guard case .needsInput(let fallback) = try await service.identify(photo) else {
            return XCTFail("A candidate from a different vintage cannot be selected as an exact match.")
        }

        XCTAssertEqual(fallback.vintageForConfirmation(from: candidate), .year(2022))
        XCTAssertEqual(fallback.manualDraft, ManualScanWineDraft(vintage: 2022))

        let identity = fallback.confirm(.year(2022), for: candidate)
        XCTAssertEqual(identity.recordIdentity, .catalog(cuveeID: cuveeID, wineID: nil, vintage: .year(2022)))
        XCTAssertNil(identity.region)

        let unreadYear = WineIdentificationFallback(candidates: [candidate],
            reading: WineLabelReading(lines: ["LOUIS JADOT"]), reason: .uncertain)
        XCTAssertEqual(unreadYear.vintageForConfirmation(from: candidate), .unknown)
        XCTAssertEqual(unreadYear.confirm(.unknown, for: candidate).recordIdentity,
            .catalog(cuveeID: cuveeID, wineID: nil, vintage: .unknown))
    }

    func testConfirmedYearUsesMatchingVariantAndKeepsSelectedCuveeName() {
        let cuveeID = UUID()
        let original = WineCatalogMatch(id: UUID(), producer: "Louis Jadot", wineName: "Couvent des Jacobins",
            vintage: 2020, region: "Other year", isExact: false, cuveeID: cuveeID)
        let matching = WineCatalogMatch(id: UUID(), producer: original.producer, wineName: original.wineName,
            vintage: 2021, region: "Bourgogne", isExact: false, cuveeID: cuveeID)
        let fallback = WineIdentificationFallback(candidates: [original, matching],
            reading: WineLabelReading(lines: ["2021"]), reason: .uncertain)
        let confirmed = fallback.confirm(.year(2021), for: original)
        XCTAssertEqual(confirmed.recordIdentity, .catalog(cuveeID: cuveeID, wineID: matching.id, vintage: .year(2021)))
        XCTAssertEqual(confirmed.region, "Bourgogne")
        XCTAssertEqual(confirmed.wineName, original.wineName)
        XCTAssertEqual(confirmed.producer, original.producer)
    }

    func testVintageDraftKeepsItsFixedWheelDefaultAndAllowsRecognizedYearsOutsideIt() {
        XCTAssertEqual(CandidateVintageDraft.wheelYears, 1950...2027)
        let unread = CandidateVintageDraft()
        XCTAssertEqual(unread.confirmedYear, 2026)
        XCTAssertNil(unread.otherYear)

        for year in [1950, 2021, 2027] {
            let draft = CandidateVintageDraft(suggestedVintage: .year(year))
            XCTAssertEqual(draft.selection, year)
            XCTAssertEqual(draft.confirmedYear, year)
            XCTAssertNil(draft.otherYear)
        }

        for year in [1800, 1949, 2028, 2099] {
            let draft = CandidateVintageDraft(suggestedVintage: .year(year))
            XCTAssertEqual(draft.selection, 2026)
            XCTAssertEqual(draft.otherYear, String(year))
            XCTAssertEqual(draft.confirmedYear, year)
        }

        var draft = CandidateVintageDraft()
        draft.otherYear = "2100"
        XCTAssertNil(draft.confirmedYear)
        draft.otherYear = "１８００"
        XCTAssertEqual(draft.confirmedYear, 1800)
    }

    func testConfirmedOlderYearUsesAvailableVintageOfTheSelectedCuvee() throws {
        let cuveeID = UUID()
        let olderID = UUID()
        let payload = """
            {"id":"\(UUID())","producer":"Louis Jadot","wine_name":"Couvent des Jacobins",
            "vintage":2023,"region":"Recent region","is_exact":false,"cuvee_id":"\(cuveeID)",
            "available_vintages":[{"id":"\(olderID)","vintage":2020,"is_non_vintage":false,"region":"Older region"}]}
            """
        let chosen = try JSONDecoder().decode(WineCatalogMatch.self, from: Data(payload.utf8))
        let other = WineCatalogMatch(id: UUID(), producer: chosen.producer, wineName: "Laforêt",
            vintage: 2020, region: "Other region", isExact: false, cuveeID: UUID())
        let fallback = WineIdentificationFallback(candidates: [chosen, other], reading: nil, reason: .uncertain)
        let confirmed = fallback.confirm(.year(2020), for: chosen)

        XCTAssertEqual(confirmed.recordIdentity, .catalog(cuveeID: cuveeID, wineID: olderID, vintage: .year(2020)))
        XCTAssertEqual(confirmed.region, "Older region")
    }

    func testOlderCatalogResponsesDecodeAndNewResponsesDistinguishExplicitNonVintage() throws {
        let legacyPayload = """
            {"id":"b1250000-0000-4000-8000-000000000010","producer":"Louis Jadot",
            "wine_name":"Couvent des Jacobins","vintage":null,"region":"Bourgogne","is_exact":false}
            """
        let legacy = try JSONDecoder().decode(WineCatalogMatch.self, from: Data(legacyPayload.utf8))
        XCTAssertNil(legacy.cuveeID)
        XCTAssertEqual(legacy.wineVintage, .unknown)

        let modernPayload = """
            {"id":"b1250000-0000-4000-8000-000000000010","producer":"Louis Jadot",
            "wine_name":"Couvent des Jacobins","vintage":null,"region":"Bourgogne","is_exact":false,
            "cuvee_id":"b1250000-0000-4000-8000-000000000011","is_non_vintage":true}
            """
        let modern = try JSONDecoder().decode(WineCatalogMatch.self, from: Data(modernPayload.utf8))
        let parent = try XCTUnwrap(modern.cuveeID)
        XCTAssertEqual(modern.wineVintage, .nonVintage)
        let fallback = WineIdentificationFallback(candidates: [modern], reading: nil, reason: .uncertain)
        XCTAssertEqual(fallback.confirm(.nonVintage, for: modern).recordIdentity,
            .catalog(cuveeID: parent, wineID: modern.id, vintage: .nonVintage))
    }

    func testNameHintsExcludeYearsAndRemainSeparateFromManualFields() {
        let reading = WineLabelReading(lines: ["2022", "２０２２ 年", "Louis Jadot", "Louis Jadot",
            "750", "Couvent des Jacobins", "Bourgogne", "France"])
        let fallback = WineIdentificationFallback(candidates: [], reading: reading, reason: .uncertain)

        XCTAssertEqual(reading.nameHints, ["Louis Jadot", "Couvent des Jacobins", "Bourgogne"])
        XCTAssertEqual(fallback.manualDraft, ManualScanWineDraft(vintage: 2022))
    }

    func testManualIdentityTrimsNamesAndKeepsVintageOptional() throws {
        let withoutYear = try XCTUnwrap(ManualScanWine(wineName: "　銘柄 ", producer: " 生産者 ", vintageText: ""))
        XCTAssertEqual(withoutYear.wineName, "銘柄")
        XCTAssertEqual(withoutYear.producer, "生産者")
        XCTAssertEqual(withoutYear.vintage, .unknown)
        XCTAssertEqual(ManualScanWine(wineName: "銘柄", producer: "造り手", vintageText: "２０２１")?.vintage, .year(2021))
        for year in [1800, 2099] {
            XCTAssertEqual(ManualScanWine(wineName: "銘柄", producer: "造り手", vintageText: String(year))?.vintage, .year(year))
        }
        for year in [1799, 2100] {
            XCTAssertNil(ManualScanWine(wineName: "銘柄", producer: "造り手", vintageText: String(year)))
        }
        XCTAssertNil(ManualScanWine(wineName: "銘柄", producer: "造り手", vintageText: "20xx"))
        XCTAssertNil(ManualScanWine(wineName: "　", producer: "造り手", vintageText: ""))
    }

    private func labeledPhoto() async throws -> ScanPhoto {
        let size = CGSize(width: 900, height: 700)
        let renderer = UIGraphicsImageRenderer(size: size)
        let bytes = renderer.jpegData(withCompressionQuality: 0.95) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 58), .foregroundColor: UIColor.black]
            ("LOUIS JADOT" as NSString).draw(at: CGPoint(x: 75, y: 60), withAttributes: style)
            ("BOURGOGNE" as NSString).draw(at: CGPoint(x: 75, y: 215), withAttributes: style)
            ("2021" as NSString).draw(at: CGPoint(x: 75, y: 380), withAttributes: style)
        }
        return try await ScanPhoto.prepare(bytes, ownerID: UUID(), mode: .label)
    }
}
