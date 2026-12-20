import SwiftUI

enum StoryTheme: String, CaseIterable, Decodable, Sendable {
    case grape
    case land
    case maker
    case glass

    var number: Int {
        switch self {
        case .grape: 1
        case .land: 2
        case .maker: 3
        case .glass: 4
        }
    }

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
        Text("\(theme.number) / \(StoryTheme.allCases.count)")
            .font(.subheadline.weight(.medium).monospacedDigit())
            .foregroundStyle(Brand.primaryInk)
            .accessibilityLabel("\(StoryTheme.allCases.count)枚中\(theme.number)枚目")
            .accessibilityIdentifier("story.progress.\(theme.rawValue)")
    }
}

struct StoryCard: View {
    enum Discovery: Int {
        case first = 1
        case second
        case third
    }

    struct DiscoveryPoint {
        let number: Discovery
        let text: String
    }

    enum Topic {
        case grape(discovery: DiscoveryPoint? = nil)
        case land(discovery: DiscoveryPoint? = nil)
        case maker(discovery: DiscoveryPoint? = nil)
        case glass(tastingFocus: String)

        var theme: StoryTheme {
            switch self {
            case .grape: .grape
            case .land: .land
            case .maker: .maker
            case .glass: .glass
            }
        }
    }

    let topic: Topic
    let explanation: String
    var plainWording: String? = nil
    var illustration: Image? = nil
    var landRegion: WineStoryEdition.LandRegion? = nil
    let source: String
    var sourceURL: URL? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("ストーリー")
                    .font(.caption)
                    .foregroundStyle(Brand.mutedInk)
                Spacer(minLength: 12)
                ProgressLabel(theme: topic.theme)
            }
            Text(topic.theme.title)
                .font(Brand.heading(.title))
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.body)
                .lineSpacing(4)

            if let plainWording {
                Text(plainWording)
                    .font(.footnote)
                    .foregroundStyle(Brand.mutedInk)
            }
            if let illustration {
                illustration
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 8))
            }
            if let landRegion, topic.theme == .land {
                VStack(alignment: .leading, spacing: 6) {
                    WineWorldAtlas(visited: [landRegion.countryCode], focusedCountry: landRegion.countryCode)
                        .frame(height: 92)
                        .padding(8)
                        .background(Brand.canvas, in: .rect(cornerRadius: 8))
                    Text("\(landRegion.name)のある国")
                        .font(.caption)
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityIdentifier("story.landMap")
                }
            }
            highlight

            Group {
                if let sourceURL {
                    Link("出典 ｜ \(source)", destination: sourceURL)
                        .frame(minHeight: 44, alignment: .leading)
                } else {
                    Text("出典 ｜ \(source)")
                }
            }
            .font(.caption)
            .foregroundStyle(Brand.mutedInk)
            .padding(.top, 4)
            .accessibilityIdentifier("story.source.\(topic.theme.rawValue)")
        }
        .foregroundStyle(Brand.primaryInk)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard(cornerRadius: 16)
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.gold)
        }
    }

    @ViewBuilder
    private var highlight: some View {
        switch topic {
        case let .grape(discovery), let .land(discovery), let .maker(discovery):
            if let discovery {
                VStack(alignment: .leading, spacing: 6) {
                    Text("発見 \(discovery.number.rawValue)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Brand.gold.opacity(0.21), in: .rect(cornerRadius: 5))
                    Text(discovery.text)
                        .font(.subheadline.weight(.medium))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.cardSurface, in: .rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.gold)
                }
            }
        case let .glass(tastingFocus):
            TastingFocusCard(text: tastingFocus)
        }
    }
}

struct TastingFocusCard: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("飲む前の注目ポイント")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.gold)
            Text(text)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Brand.ivory)
                .accessibilityIdentifier("story.tastingFocus")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.burgundy, in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.gold.opacity(0.45))
        }
    }
}

@MainActor
struct StoryBottle {
    let image: UIImage?
    let producer: String
    let name: String
    let region: String?
    let vintage: WineVintage
    var grapes: [String] = []

    private var attributes: String {
        var parts = [region].compactMap { $0 } + grapes
        switch vintage {
        case .year(let year): parts.append("\(year)年")
        case .nonVintage: parts.append("ラベルに年の表記なし")
        case .unknown: break
        }
        return parts.joined(separator: " ・ ")
    }

    private func details(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 6) {
            Text(producer)
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            Text(name)
                .font(Brand.heading(centered ? .title : .title2))
                .accessibilityIdentifier("story.wineName")
            if !attributes.isEmpty {
                Text(attributes)
                    .font(.footnote)
                    .foregroundStyle(Brand.mutedInk)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var photo: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityLabel("ボトルの写真")
                .accessibilityIdentifier("scan.preview")
        }
    }

    var cover: some View {
        VStack(spacing: 16) {
            photo.frame(height: 224)
            details(centered: true)
        }
    }

    var header: some View {
        HStack(spacing: 16) {
            photo.frame(width: 72, height: 140)
            details(centered: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StorySources: View {
    let edition: WineStoryEdition

    var body: some View {
        DisclosureGroup {
            ForEach(edition.sources, id: \.url) { source in
                if let url = source.linkURL {
                    Link(source.label, destination: url)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                } else {
                    Text(source.label)
                }
            }
        } label: {
            Text("出典 ｜ \(edition.publisherNames)")
                .font(.caption)
                .foregroundStyle(Brand.mutedInk)
                .frame(minHeight: 44, alignment: .leading)
        }
        .font(.footnote)
        .multilineTextAlignment(.leading)
        .tint(Brand.burgundy)
        .accessibilityIdentifier("story.sources")
    }
}

struct StorySummary<Notice: View, Actions: View>: View {
    let edition: WineStoryEdition
    let bottle: StoryBottle
    @ViewBuilder let notice: () -> Notice
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                bottle.header
                VStack(alignment: .leading, spacing: 12) {
                    Text(edition.discoveryTitle ?? "ストーリーを読み終えました")
                        .font(Brand.heading(.title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("story.summary")
                    ForEach(edition.discoveries) { discovery in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("発見 \(discovery.id)")
                                .font(.caption.weight(.semibold))
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Brand.gold.opacity(0.21), in: .rect(cornerRadius: 5))
                            Text(discovery.text)
                                .font(.subheadline.weight(.medium))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("story.discovery.\(discovery.id)")
                    }
                    if let focus = edition.tastingFocus {
                        Divider()
                        Text(focus)
                            .font(.body)
                            .accessibilityIdentifier("story.tastingFocus")
                    }
                    StorySources(edition: edition)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperCard(cornerRadius: 16)
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.gold) }
                notice()
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            StoryControls(content: actions)
        }
    }
}

struct StoryAction: View {
    let title: LocalizedStringKey
    let id: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) {
        self.title = title
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
                .foregroundStyle(Brand.burgundy)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Brand.gold)
        .accessibilityIdentifier(id)
    }
}

struct StoryControls<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        GlassEffectContainer(spacing: 8) {
            layout { content() }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }
}
