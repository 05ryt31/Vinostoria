import SwiftUI

enum WineRating: Int, CaseIterable, Hashable {
    case one = 1
    case two
    case three
    case four
    case five

    func includes(_ star: Self) -> Bool {
        star.rawValue <= rawValue
    }
}

struct RatingStars: View {
    @Binding var rating: WineRating?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(WineRating.allCases, id: \.self) { star in
                Button {
                    rating = star
                } label: {
                    Image(systemName: rating?.includes(star) == true ? "star.fill" : "star")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(rating?.includes(star) == true ? Brand.accentInk : Brand.mutedInk)
                .accessibilityLabel("\(star.rawValue)つ星")
                .accessibilityAddTraits(rating == star ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("星評価")
    }
}
