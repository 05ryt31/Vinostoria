import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Vinostoria

@MainActor
final class ScanPhotoTests: XCTestCase {
    func testPreparationBakesOrientationAndRemovesLocation() async throws {
        let ownerID = UUID()
        let input = try imageData(width: 320, height: 480, properties: [
            kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.0,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 139.0,
                kCGImagePropertyGPSLongitudeRef: "E"
            ]
        ])
        let original = try XCTUnwrap(CGImageSourceCreateWithData(input as CFData, nil))
        let originalProperties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(original, 0, nil) as NSDictionary?)
        XCTAssertNotNil(originalProperties[kCGImagePropertyGPSDictionary])

        let photo = try await ScanPhoto.prepare(input, ownerID: ownerID, mode: .label)
        let destination = try XCTUnwrap(CGImageSourceCreateWithData(photo.jpegData as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(destination, 0, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(destination, 0, nil) as NSDictionary?)

        XCTAssertEqual(photo.ownerID, ownerID)
        XCTAssertEqual(photo.mode, .label)
        XCTAssertEqual(CGImageSourceGetType(destination) as String?, UTType.jpeg.identifier)
        XCTAssertEqual(image.width, 480)
        XCTAssertEqual(image.height, 320)
        XCTAssertEqual(properties[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
    }

    func testPreparationDownsamplesWithoutChangingFraming() async throws {
        let input = try imageData(width: 3000, height: 1500, type: .png)
        let photo = try await ScanPhoto.prepare(input, ownerID: UUID(), mode: .bottle)
        let destination = try XCTUnwrap(CGImageSourceCreateWithData(photo.jpegData as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(destination, 0, nil))

        XCTAssertEqual(image.width, 2560)
        XCTAssertEqual(image.height, 1280)
        XCTAssertLessThanOrEqual(photo.jpegData.count, 20 * 1024 * 1024)
    }

    func testPreparationRejectsNonImageData() async throws {
        do {
            _ = try await ScanPhoto.prepare(Data("not an image".utf8), ownerID: UUID(), mode: .bottle)
            XCTFail("Unrecognized image bytes must be rejected.")
        } catch let error as ScanPhoto.PreparationError {
            XCTAssertEqual(error, .invalidImage)
        }
    }

    func testPreparationReadsAFileBackedLibraryImage() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try imageData(width: 120, height: 240, type: .tiff).write(to: file)

        let photo = try await ScanPhoto.prepare(file: file, ownerID: UUID(), mode: .label)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(photo.jpegData as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 120)
        XCTAssertEqual(image.height, 240)
    }

    func testBottlePhotoPathMatchesExistingPolicy() throws {
        let owner = try XCTUnwrap(UUID(uuidString: "fee94f4d-9943-4c88-8b12-9afd76835e1e"))
        let record = try XCTUnwrap(UUID(uuidString: "9f73b0f6-1f2e-4ea1-952b-88928edcce7e"))
        let prefix = owner.uuidString.lowercased()
        let generated = BottlePhotoStorage.path(ownerID: owner, recordID: record)

        XCTAssertEqual(generated, "\(prefix)/9f73b0f6-1f2e-4ea1-952b-88928edcce7e.jpg")
        XCTAssertEqual(BottlePhotoStorage.ownerID(for: generated), owner)
        XCTAssertEqual(BottlePhotoStorage.ownerID(for: "\(prefix)/_previous-bottle.HEIC"), owner)
        for malformed in ["\(prefix)/", "\(prefix)/../other.jpg", "\(prefix)/%2e%2e.jpg",
                          "\(prefix)/file.jpg?token=123", "\(prefix)/file.jpg\n", "\(owner.uuidString)/file.jpg"] {
            XCTAssertNil(BottlePhotoStorage.ownerID(for: malformed), malformed)
        }
    }

    private func imageData(width: Int, height: Int, type: UTType = .jpeg, properties: [CFString: Any] = [:]) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 0.18, green: 0.06, blue: 0.04, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return bytes as Data
    }
}
