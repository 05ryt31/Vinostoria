import SwiftUI

struct BottleRecordCard: View {
    let photo: Image?
    let name: String
    let producer: String
    let region: String
    let grape: String?
    let vintage: String?
    let rating: WineRating
    let tastedOn: Date

    var body: some View {
        HStack(spacing: 12) {
            BottleThumbnail(photo: photo, width: 40)

            VStack(alignment: .leading, spacing: 4) {
                Text(producer)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                Text(name)
                    .font(Brand.heading(.headline))
                    .foregroundStyle(Brand.burgundy)
                Text([region, grape, vintage].compactMap { $0 }.joined(separator: " ・ "))
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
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
        .background(Brand.paper, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.line)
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
        .foregroundStyle(Brand.burgundy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("自分の評価、5つ星中\(rating.rawValue)つ")
    }

    private var dateLabel: some View {
        Text(tastedOn, format: .dateTime.year().month().day().locale(Locale(identifier: "ja_JP")))
            .font(.caption)
            .foregroundStyle(Brand.muted)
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
            .foregroundStyle(Brand.burgundy)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Brand.paper, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.line)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BottleThumbnail: View {
    let photo: Image?
    let width: CGFloat

    var body: some View {
        Rectangle()
            .fill(Brand.ivory)
            .frame(width: width, height: width * 2.2)
            .overlay {
                if let photo {
                    photo
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "wineglass")
                        .font(.body)
                        .foregroundStyle(Brand.muted)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
