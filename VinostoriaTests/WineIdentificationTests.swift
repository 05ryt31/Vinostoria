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
        XCTAssertNil(WineLabelReading(lines: ["2100", "750"]).vintage)

        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(reading)) as? [String: Any]
        XCTAssertEqual(payload?["label_lines"] as? [String], reading.lines)
        XCTAssertEqual(payload?["label_vintage"] as? Int, 2021)
    }

    func testExactResultUsesTheCapturedPhotoOwner() async throws {
        let photo = try await labeledPhoto()
        let wine = WineCatalogMatch(id: UUID(), producer: "Louis Jadot", wineName: "Couvent des Jacobins",
            vintage: 2021, region: "Bourgogne", isExact: true)
        let service = WineIdentificationService(recognize: { data in
            XCTAssertEqual(data, photo.jpegData)
            return .init(lines: ["LOUIS JADOT", "2021"])
        }) { reading, ownerID in
            XCTAssertEqual(ownerID, photo.ownerID)
            XCTAssertEqual(reading.vintage, 2021)
            return [wine]
        }

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .exact(wine))
    }

    func testUnreadablePhotoSkipsLookup() async throws {
        let photo = try await labeledPhoto()
        let service = WineIdentificationService(recognize: { _ in .init(lines: []) }) { _, _ in
            XCTFail("No label text should make a network request.")
            return []
        }

        let result = try await service.identify(photo)
        XCTAssertEqual(result, .needsInput(.init(candidates: [], vintage: nil, reason: .unreadable)))
    }

    func testLookupFailureAndAmbiguityPreserveTheRecognizedVintage() async throws {
        let photo = try await labeledPhoto()
        let recognized: @Sendable (Data) async throws -> WineLabelReading = { _ in .init(lines: ["2021"]) }
        let candidates = (0..<4).map { index in
            WineCatalogMatch(id: UUID(), producer: "生産者", wineName: "候補 \(index)",
                vintage: 2021, region: "産地", isExact: index < 2)
        }
        let uncertain = WineIdentificationService(recognize: recognized) { _, _ in candidates }
        let offline = WineIdentificationService(recognize: recognized) { _, _ in throw URLError(.notConnectedToInternet) }

        let uncertainResult = try await uncertain.identify(photo)
        let offlineResult = try await offline.identify(photo)
        XCTAssertEqual(uncertainResult, .needsInput(.init(candidates: Array(candidates.prefix(3)), vintage: 2021, reason: .uncertain)))
        XCTAssertEqual(offlineResult, .needsInput(.init(candidates: [], vintage: 2021, reason: .unavailable)))
    }

    func testCancellationIsNotARequestForManualInput() async throws {
        let photo = try await labeledPhoto()
        let service = WineIdentificationService(recognize: { _ in throw CancellationError() }) { _, _ in
            XCTFail("Cancelled text recognition should not start a lookup.")
            return []
        }
        do {
            _ = try await service.identify(photo)
            XCTFail("Cancellation should propagate to the dismissed scan.")
        } catch is CancellationError {}
    }

    func testManualIdentityTrimsNamesAndKeepsVintageOptional() throws {
        let withoutYear = try XCTUnwrap(ManualScanWine(wineName: "　銘柄 ", producer: " 生産者 ", vintageText: ""))
        XCTAssertEqual(withoutYear.wineName, "銘柄")
        XCTAssertEqual(withoutYear.producer, "生産者")
        XCTAssertNil(withoutYear.vintage)
        XCTAssertEqual(ManualScanWine(wineName: "銘柄", producer: "造り手", vintageText: "２０２１")?.vintage, 2021)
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
