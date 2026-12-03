import SwiftUI
import UIKit
import XCTest
@testable import Vinostoria

@MainActor
final class WineWorldAtlasTests: XCTestCase {
    private let size = CGSize(width: 360, height: 184)

    func testCountryTapsUseBundledOutlinesAndVisitedState() throws {
        let map = try XCTUnwrap(WineWorldGeography.bundled)
        let projection = try XCTUnwrap(map.projection(in: size, focusedCountry: nil))
        let visited: Set<String> = ["FR", "US", "JP", "TW", "ZA"]

        let knownLand = [(2.35, 48.86, "FR"), (-98.58, 39.83, "US"), (138.57, 35.66, "JP"), (120.96, 23.70, "TW")]
        for (longitude, latitude, code) in knownLand {
            let point = CGPoint(x: longitude, y: -latitude).applying(projection)
            XCTAssertEqual(map.visitedCountry(at: point, in: size, focusedCountry: nil, visited: visited), code)
        }

        for (longitude, latitude) in [(-0.13, 51.51), (-30.0, 22.0), (28.4, -29.5)] {
            let point = CGPoint(x: longitude, y: -latitude).applying(projection)
            XCTAssertNil(map.visitedCountry(at: point, in: size, focusedCountry: nil, visited: visited))
        }
        XCTAssertNil(map.visitedCountry(at: .zero, in: .zero, focusedCountry: nil, visited: visited))
    }

    func testFocusFitsTheMainlandAndFallsBackForUnknownCountry() throws {
        let map = try XCTUnwrap(WineWorldGeography.bundled)
        let world = try XCTUnwrap(map.projection(in: size, focusedCountry: nil))
        let france = try XCTUnwrap(map.projection(in: size, focusedCountry: "FR"))
        let mainland = try XCTUnwrap(map.countries.first { $0.code == "FR" }).mainland

        XCTAssertGreaterThan(france.a, world.a)
        XCTAssertTrue(CGRect(origin: .zero, size: size).contains(mainland.applying(france)))
        let paris = CGPoint(x: 2.35, y: -48.86).applying(france)
        XCTAssertEqual(map.visitedCountry(at: paris, in: size, focusedCountry: "FR", visited: ["FR"]), "FR")
        let frenchGuiana = CGPoint(x: -53.12, y: -3.94).applying(france)
        XCTAssertFalse(CGRect(origin: .zero, size: size).contains(frenchGuiana))
        XCTAssertEqual(map.projection(in: size, focusedCountry: "XX"), world)
    }

    func testZoomKeepsTheDrawnRegionInTheSameCountryHitArea() throws {
        let map = try XCTUnwrap(WineWorldGeography.bundled)
        let bourgogne = CGPoint(x: 4.84, y: -47.02)
        let world = try XCTUnwrap(map.projection(in: size, focusedCountry: nil))
        let zoom = try XCTUnwrap(map.projection(in: size, focusedCountry: nil, zoomedCountries: ["FR"]))
        XCTAssertGreaterThan(zoom.a, world.a)

        for transform in [world, zoom] {
            let point = bourgogne.applying(transform)
            XCTAssertEqual(map.visitedCountry(at: point, in: size, projection: transform, visited: ["FR"]), "FR")
        }
    }

    func testZoomFitsRecordedMainlandsWithoutRegionMarkers() throws {
        let map = try XCTUnwrap(WineWorldGeography.bundled)
        let size = CGSize(width: 345, height: 294)
        let frame = CGRect(origin: .zero, size: size)
        let world = try XCTUnwrap(map.projection(in: size, focusedCountry: nil))
        for code in ["JP", "CL", "NZ", "AU"] {
            let mainland = try XCTUnwrap(map.countries.first { $0.code == code }).mainland
            let zoom = try XCTUnwrap(map.projection(in: size, focusedCountry: nil, zoomedCountries: [code]))
            XCTAssertGreaterThan(zoom.a, 2 * world.a, code)
            XCTAssertTrue(frame.contains(mainland.applying(zoom)), code)
            XCTAssertEqual(mainland.midX * zoom.a + zoom.tx, frame.midX, accuracy: 0.001, code)
            XCTAssertEqual(mainland.midY * zoom.d + zoom.ty, frame.midY, accuracy: 0.001, code)
        }

        let visited: Set<String> = ["CL", "NZ"]
        let zoom = try XCTUnwrap(map.projection(in: size, focusedCountry: nil, zoomedCountries: visited))
        for code in visited {
            let mainland = try XCTUnwrap(map.countries.first { $0.code == code }).mainland
            XCTAssertTrue(frame.contains(mainland.applying(zoom)), code)
        }
    }

    func testOnlyKnownRecordedRegionsBecomeMarkersAndUseTheCatalogID() throws {
        let location = VisitedWineRegion.MapLocation(latitude: 47.02, longitude: 4.84, sourceURL: "https://bourgogne-maps.fr/")
        let known = VisitedWineRegion(id: UUID(), name: "Bourgogne", recordCount: 1, slug: "bourgogne", mapLocation: location)
        let unknown = VisitedWineRegion(id: UUID(), name: "Bourgogne", recordCount: 1, slug: "another-region")
        let notRecorded = VisitedWineRegion(id: UUID(), name: "California", recordCount: 0, slug: "california", mapLocation: location)
        let countries = [
            VisitedWineCountry(code: "FR", name: "フランス", recordCount: 2, regions: [known, unknown]),
            VisitedWineCountry(code: "US", name: "アメリカ", recordCount: 0, regions: [notRecorded])
        ]

        let markers = WineMapLocations.principalMarkers(in: countries)
        XCTAssertEqual(markers.map(\.id), [known.id])
        XCTAssertEqual(markers.first?.point, CGPoint(x: 4.84, y: -47.02))
        XCTAssertTrue(WineMapLocations.principalMarkers(in: []).isEmpty)
    }

    func testRegionalArtworkPinsUseOnlyRecordedChildrenOfThatRegion() throws {
        let region = VisitedWineRegion(id: UUID(), name: "ブルゴーニュ", recordCount: 2, slug: "bourgogne")
        let chablis = VisitedWineRegion(
            id: UUID(), name: "シャブリ", recordCount: 1, parentRegionID: region.id, slug: "chablis"
        )
        let empty = VisitedWineRegion(
            id: UUID(), name: "プイィ・フュイッセ", recordCount: 0, parentRegionID: region.id, slug: "pouilly-fuisse"
        )
        let unmapped = VisitedWineRegion(
            id: UUID(), name: "別の産地", recordCount: 1, parentRegionID: region.id, slug: "other"
        )
        let unrelated = VisitedWineRegion(
            id: UUID(), name: "ジュヴレ・シャンベルタン", recordCount: 1,
            parentRegionID: UUID(), slug: "gevrey-chambertin"
        )
        let country = VisitedWineCountry(
            code: "FR", name: "フランス", recordCount: 2,
            regions: [region], subregions: [chablis, empty, unmapped, unrelated]
        )
        let geography = try XCTUnwrap(WineRegionGeography(country: country.code, slug: region.slug))
        let pins = geography.markers(for: country.children(of: region))
        XCTAssertEqual(pins.map(\.id), [chablis.id])
        XCTAssertNil(WineRegionGeography(country: country.code, slug: "unknown"))
        XCTAssertNotNil(WineRegionGeography(country: "US", slug: "california"))
    }

    func testRegionalPinPositionsFollowTheReferenceGeography() throws {
        let references: [(WineRegionGeography, String, CGPoint)] = [
            (.burgundy, "chablis", CGPoint(x: 88, y: 38)),
            (.burgundy, "gevrey-chambertin", CGPoint(x: 260, y: 94)),
            (.burgundy, "pouilly-fuisse", CGPoint(x: 226, y: 183)),
            (.california, "anderson-valley", CGPoint(x: 79, y: 83)),
            (.california, "santa-barbara-county", CGPoint(x: 129, y: 161))
        ]
        for (geography, slug, expected) in references {
            let region = VisitedWineRegion(id: UUID(), name: slug, recordCount: 1, slug: slug)
            let marker = try XCTUnwrap(geography.markers(for: [region]).first)
            XCTAssertEqual(marker.id, region.id)
            XCTAssertEqual(marker.point.x, expected.x, accuracy: 1, slug)
            XCTAssertEqual(marker.point.y, expected.y, accuracy: 1, slug)
        }
    }

    func testCanvasRendersTheVisitedFillInBothAppearances() throws {
        let map = try XCTUnwrap(WineWorldGeography.bundled)
        let projection = try XCTUnwrap(map.projection(in: size, focusedCountry: nil))
        let paris = CGPoint(x: 2.35, y: -48.86).applying(projection)
        let britain = CGPoint(x: -2.7, y: -54.3).applying(projection)
        let atlantic = CGPoint(x: -30, y: -22).applying(projection)

        for scheme in [ColorScheme.light, .dark] {
            let mapView = WineWorldAtlas(visited: ["FR", "US", "JP"])
                .frame(width: size.width, height: size.height)
                .background(Brand.canvas)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: mapView)
            let image = try XCTUnwrap(renderer.uiImage)
            let bitmap = try XCTUnwrap(image.cgImage)

            XCTAssertNotEqual(try pixel(in: bitmap, at: paris), try pixel(in: bitmap, at: britain))
            XCTAssertNotEqual(try pixel(in: bitmap, at: britain), try pixel(in: bitmap, at: atlantic))
            XCTAssertNotEqual(try pixel(in: bitmap, at: paris), try pixel(in: bitmap, at: atlantic))

            let attachment = XCTAttachment(image: image)
            attachment.name = scheme == .light ? "World atlas – light" : "World atlas – dark"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func pixel(in image: CGImage, at point: CGPoint) throws -> [UInt8] {
        let sample = try XCTUnwrap(image.cropping(to: CGRect(x: point.x.rounded(), y: point.y.rounded(),
                                                            width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                                   bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return rgba
    }
}
