import SwiftUI

enum StoryTheme: Int, CaseIterable {
    case grape = 1
    case land
    case maker
    case glass

    var title: LocalizedStringKey {
        switch self {
        case .grape: "ぶどう"
        case .land: "土地"
        case .maker: "造り手"
        case .glass: "グラス"
        }
    }
}

struct ProgressLabel: View {
    let theme: StoryTheme

    var body: some View {
        Text("\(theme.rawValue) / \(StoryTheme.allCases.count)")
            .font(.subheadline.weight(.medium).monospacedDigit())
            .foregroundStyle(Brand.burgundy)
            .accessibilityLabel("\(StoryTheme.allCases.count)枚中\(theme.rawValue)枚目")
    }
}

struct StoryCard: View {
    enum Discovery: Int {
        case first = 1
        case second
        case third
    }

    enum Highlight {
        case discovery(Discovery, String)
        case tastingFocus(String)
    }

    let theme: StoryTheme
    let explanation: String
    var plainWording: String? = nil
    var illustration: Image? = nil
    var highlight: Highlight? = nil
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("ストーリー")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                Spacer(minLength: 12)
                ProgressLabel(theme: theme)
            }
            Text(theme.title)
                .font(Brand.heading(.title))
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.body)
                .lineSpacing(4)

            if let plainWording {
                Text(plainWording)
                    .font(.footnote)
                    .foregroundStyle(Brand.muted)
            }
            if let illustration {
                illustration
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 8))
            }
            if let highlight {
                highlightView(highlight)
            }

            Text("出典 ｜ \(source)")
                .font(.caption)
                .foregroundStyle(Brand.muted)
                .padding(.top, 4)
        }
        .foregroundStyle(Brand.burgundy)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.ivory, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.gold)
        }
    }

    @ViewBuilder
    private func highlightView(_ highlight: Highlight) -> some View {
        switch highlight {
        case let .discovery(discovery, text):
            VStack(alignment: .leading, spacing: 6) {
                Text("発見 \(discovery.rawValue)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Brand.gold.opacity(0.21), in: .rect(cornerRadius: 5))
                Text(text)
                    .font(.subheadline.weight(.medium))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.paper, in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.gold)
            }
        case let .tastingFocus(text):
            VStack(alignment: .leading, spacing: 6) {
                Text("飲む前の注目ポイント")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.gold)
                Text(text)
                    .font(Brand.heading(.title3))
                    .foregroundStyle(Brand.ivory)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.burgundy, in: .rect(cornerRadius: 8))
        }
    }
}
