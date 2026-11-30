import ImageIO
import SwiftUI
import UIKit

struct SavedBottleRecordRow: View {
    let record: WineRecordDetail
    let loadPhoto: @Sendable (String, UUID) async throws -> Data

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: (path: String, image: Image)?

    var body: some View {
        Group {
            if let rating = WineRating(rawValue: record.record.stars),
               let day = try? Date.ISO8601FormatStyle(timeZone: .autoupdatingCurrent).year().month().day()
                .parse(record.record.tastedOn) {
                BottleRecordCard(
                    photo: thumbnail?.path == record.record.photoPath ? thumbnail?.image : nil,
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
        .task(id: record.record.photoPath) {
            let path = record.record.photoPath
            guard thumbnail?.path != path,
                  let data = try? await loadPhoto(path, record.record.ownerID),
                  !Task.isCancelled else { return }
            let longestSide = Int((88 * displayScale).rounded(.up))
            let photo = await Task.detached(priority: .utility) {
                Self.makeThumbnail(from: data, longestSide: longestSide)
            }.value
            if let photo, !Task.isCancelled {
                thumbnail = (path, Image(uiImage: UIImage(cgImage: photo)))
            }
        }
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
