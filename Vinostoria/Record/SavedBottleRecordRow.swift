import ImageIO
import SwiftUI
import UIKit

struct SavedBottleRecordRow: View {
    let record: WineRecordDetail
    let loadPhoto: @Sendable (String, UUID) async throws -> Data

    var loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data = { _, _ in
        throw AuthenticationFailure.configurationUnavailable
    }

    struct Thumbnail: Sendable {
        let image: CGImage
        let isCatalog: Bool
    }

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: (record: WineRecord, image: Image, isCatalog: Bool)?

    var body: some View {
        Group {
            if let rating = WineRating(rawValue: record.record.stars),
               let day = try? Date.ISO8601FormatStyle(timeZone: .autoupdatingCurrent).year().month().day()
                .parse(record.record.tastedOn) {
                BottleRecordCard(
                    photo: thumbnail?.record == record.record ? thumbnail?.image : nil,
                    photoIsCatalog: thumbnail?.record == record.record && thumbnail?.isCatalog == true,
                    name: record.wineName,
                    producer: record.producer,
                    region: record.regionName,
                    grape: record.grapes.isEmpty ? nil : record.grapes.joined(separator: "／"),
                    vintage: record.record.harvestYear.map { "\($0)年" } ?? (record.record.isNonVintage ? "収穫年表記なし" : nil),
                    rating: rating,
                    tastedOn: day
                )
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.producer)
                        .font(.caption)
                        .foregroundStyle(Brand.mutedInk)
                    Text(record.wineName)
                        .font(Brand.heading(.headline))
                        .foregroundStyle(Brand.primaryInk)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: record.record) {
            let saved = record.record
            guard thumbnail?.record != saved else { return }
            let longestSide = Int((88 * displayScale).rounded(.up))
            let loadCatalog = loadCatalogPhoto
            let loadCaptured = loadPhoto
            let cover = await Self.loadThumbnail(
                cuveeID: saved.cuveeID,
                longestSide: longestSide,
                loadCatalog: { try await loadCatalog($0, saved.ownerID) },
                loadCaptured: { try await loadCaptured(saved.photoPath, saved.ownerID) }
            )
            if let cover, !Task.isCancelled {
                thumbnail = (saved, Image(uiImage: UIImage(cgImage: cover.image)), cover.isCatalog)
            }
        }
    }

    nonisolated static func loadThumbnail(
        cuveeID: UUID?,
        longestSide: Int,
        loadCatalog: @Sendable (UUID) async throws -> Data,
        loadCaptured: @Sendable () async throws -> Data
    ) async -> Thumbnail? {
        if let cuveeID, let data = try? await loadCatalog(cuveeID), !Task.isCancelled,
           let image = makeThumbnail(from: data, longestSide: longestSide) {
            return Thumbnail(image: image, isCatalog: true)
        }
        guard !Task.isCancelled, let data = try? await loadCaptured(), !Task.isCancelled,
              let image = makeThumbnail(from: data, longestSide: longestSide) else { return nil }
        return Thumbnail(image: image, isCatalog: false)
    }

    nonisolated private static func makeThumbnail(from data: Data, longestSide: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
