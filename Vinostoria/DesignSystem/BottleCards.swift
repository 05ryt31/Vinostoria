import SwiftUI

struct BottleRecordCard: View {
    let photo: Image?
    let name: String
    let producer: String
    let region: String?
    let grape: String?
    let vintage: String?
    let rating: WineRating
    let tastedOn: Date

    private var metadata: String {
        [region, grape, vintage].compactMap { $0 }.joined(separator: " ・ ")
    }

    var body: some View {
        HStack(spacing: 12) {
            BottleThumbnail(photo: photo, width: 40)

            VStack(alignment: .leading, spacing: 4) {
                Text(producer)
                    .font(.caption)
                    .foregroundStyle(Brand.mutedInk)
                Text(name)
                    .font(Brand.heading(.headline))
                    .foregroundStyle(Brand.primaryInk)
                if !metadata.isEmpty {
                    Text(metadata)
                        .font(.caption)
                        .foregroundStyle(Brand.mutedInk)
                }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        ratingSummary
                        Spacer(minLength: 8)
                        dateLabel
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        ratingSummary
                        dateLabel
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.rule)
        }
        .accessibilityElement(children: .combine)
    }

    private var ratingSummary: some View {
        HStack(spacing: 2) {
            ForEach(WineRating.allCases, id: \.self) { star in
                Image(systemName: rating.includes(star) ? "star.fill" : "star")
            }
        }
        .font(.caption2)
        .foregroundStyle(Brand.primaryInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("自分の評価、5つ星中\(rating.rawValue)つ")
    }

    private var dateLabel: some View {
        Text(tastedOn, format: .dateTime.year().month().day())
            .font(.caption)
            .foregroundStyle(Brand.mutedInk)
    }
}

struct ConnectionCard: View {
    let photo: Image?
    let previousBottle: String
    let connection: String

    var body: some View {
        HStack(spacing: 12) {
            BottleThumbnail(photo: photo, width: 37)

            VStack(alignment: .leading, spacing: 5) {
                Text(previousBottle)
                    .font(Brand.heading(.subheadline))
                Text(connection)
                    .font(.subheadline)
            }
            .foregroundStyle(Brand.primaryInk)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.rule)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BottleThumbnail: View {
    let photo: Image?
    let width: CGFloat

    var body: some View {
        Rectangle()
            .fill(Brand.storySurface)
            .frame(width: width, height: width * 2.2)
            .overlay {
                if let photo {
                    photo
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "wineglass")
                        .font(.body)
                        .foregroundStyle(Brand.mutedInk)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
