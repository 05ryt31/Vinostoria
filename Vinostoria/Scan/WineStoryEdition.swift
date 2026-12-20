import Foundation

struct WineStoryLookup: Sendable {
    let cuveeID: UUID
    let wineID: UUID?
    let ownerID: UUID
}

struct WineStoryEdition: Decodable, Identifiable, Sendable {
    struct Discovery: Identifiable, Sendable {
        let id: Int
        let text: String
    }

    struct Source: Decodable, Sendable {
        let title: String
        let publisher: String
        let url: String

        var label: String { "\(publisher)　\(title)" }

        var linkURL: URL? {
            guard let url = URL(string: url),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil else { return nil }
            return url
        }
    }

    struct Card: Decodable, Sendable {
        let theme: StoryTheme
        let body: String
        let plainWording: String?
        let discoveryNumber: Int?
        let discoveryText: String?
        let tastingFocus: String?
        let source: Source

        var discovery: Discovery? {
            guard let discoveryNumber, let discoveryText else { return nil }
            return Discovery(id: discoveryNumber, text: discoveryText)
        }

        private enum CodingKeys: String, CodingKey {
            case theme, body
            case plainWording = "plain_wording"
            case discoveryNumber = "discovery_number"
            case discoveryText = "discovery_text"
            case tastingFocus = "tasting_focus"
            case source = "sources"
        }
    }

    struct LandRegion: Decodable, Sendable {
        let countryCode: String
        let name: String

        private enum CodingKeys: String, CodingKey {
            case countryCode = "country_code"
            case name = "name_ja"
        }
    }

    private struct StoryWine: Decodable {
        let region: LandRegion?
    }

    let id: UUID
    let cards: [Card]
    let landRegion: LandRegion?

    var discoveries: [Discovery] {
        cards.compactMap(\.discovery).sorted { $0.id < $1.id }
    }

    var discoveryTitle: String? {
        let count = discoveries.count
        return count == 0 ? nil : "この1本の発見は\(count)つ"
    }

    var tastingFocus: String? { cards.last?.tastingFocus }

    var sources: [Source] {
        var seen = Set<String>()
        return cards.map(\.source).filter { seen.insert($0.url).inserted }
    }

    var publisherNames: String {
        var seen = Set<String>()
        return sources.map(\.publisher).filter { seen.insert($0).inserted }.joined(separator: " / ")
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        landRegion = try container.decodeIfPresent(StoryWine.self, forKey: .wine)?.region
        cards = try container.decode([Card].self, forKey: .cards)
            .sorted { $0.theme.number < $1.theme.number }
        let numbers = cards.compactMap(\.discoveryNumber)
        guard cards.map(\.theme) == StoryTheme.allCases,
              numbers.allSatisfy((1...3).contains), Set(numbers).count == numbers.count,
              cards.allSatisfy({ card in
                  (card.discoveryNumber == nil) == (card.discoveryText == nil)
                      && (card.theme == .glass
                          ? card.tastingFocus != nil && card.discovery == nil
                          : card.tastingFocus == nil)
              }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .cards, in: container, debugDescription: "The published story has invalid cards."
            )
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, wine
        case cards = "wine_story_cards"
    }
}

struct ScanTastingHandoff {
    let photo: ScanPhoto
    let wine: ScannedWineIdentity
    let edition: WineStoryEdition?

    var storyID: UUID? { edition?.id }
}
