import Foundation
import Supabase

enum WineStyle: String, Sendable {
    case red
    case white
    case rose
    case orange

    var label: String {
        switch self {
        case .red: "赤"
        case .white: "白"
        case .rose: "ロゼ"
        case .orange: "オレンジ"
        }
    }
}

struct WineRecordDetail: Equatable, Identifiable, Sendable {
    let record: WineRecord
    let producer: String
    let wineName: String
    let regionID: UUID?
    let regionName: String?
    let principalRegionID: UUID?
    let principalRegionName: String?
    let countryCode: String?
    let countryName: String?
    let grapes: [String]
    let style: WineStyle?

    var id: UUID { record.id }

    var originLabel: String? {
        if let countryName, let regionName, countryName != regionName {
            return "\(countryName) ・ \(regionName)"
        }
        return regionName ?? countryName
    }
}

extension WineRecordDetail: Decodable {
    private enum CodingKeys: String, CodingKey {
        case producer, grapes, style
        case wineName = "wine_name"
        case regionID = "region_id"
        case regionName = "region_name"
        case principalRegionID = "principal_region_id"
        case principalRegionName = "principal_region_name"
        case countryCode = "country_code"
        case countryName = "country_name"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        record = try WineRecord(from: decoder)
        producer = try values.decode(String.self, forKey: .producer)
        wineName = try values.decode(String.self, forKey: .wineName)
        regionID = try values.decodeIfPresent(UUID.self, forKey: .regionID)
        regionName = try values.decodeIfPresent(String.self, forKey: .regionName)
        principalRegionID = try values.decodeIfPresent(UUID.self, forKey: .principalRegionID)
        principalRegionName = try values.decodeIfPresent(String.self, forKey: .principalRegionName)
        countryCode = try values.decodeIfPresent(String.self, forKey: .countryCode)
        countryName = try values.decodeIfPresent(String.self, forKey: .countryName)
        grapes = try values.decode([String].self, forKey: .grapes)
        let styleCode = try values.decodeIfPresent(String.self, forKey: .style)
        style = styleCode.flatMap(WineStyle.init(rawValue:))
    }
}

enum SavedWineStory: Sendable {
    case original(WineStoryEdition)
    case updated(WineStoryEdition)
    case withdrawn
}

struct WineRecordDetailClient: Sendable {
    enum Failure: Error {
        case recordUnavailable
        case storyUnavailable
    }

    private struct StoryRow: Decodable {
        enum Status: String, Decodable {
            case original, updated, withdrawn
        }

        let editionID: UUID?
        let status: Status

        enum CodingKeys: String, CodingKey {
            case editionID = "edition_id"
            case status
        }
    }

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    func detail(recordID: UUID, ownerID: UUID) async throws -> WineRecordDetail {
        let client = try await client(for: ownerID)
        let matches: [WineRecordDetail] = try await client.from("wine_record_details")
            .select()
            .eq("id", value: recordID)
            .eq("user_id", value: ownerID)
            .limit(1)
            .execute().value

        try await validateOwner(ownerID)
        guard let detail = matches.first,
              detail.id == recordID,
              detail.record.ownerID == ownerID else {
            throw Failure.recordUnavailable
        }
        return detail
    }

    func savedStory(_ record: WineRecord) async throws -> SavedWineStory? {
        guard let storyID = record.storyID else { return nil }
        let client = try await client(for: record.ownerID)
        let rows: [StoryRow] = try await client
            .rpc("saved_wine_story", params: ["p_record_id": record.id])
            .execute().value

        try await validateOwner(record.ownerID)
        guard let row = rows.first else { throw Failure.recordUnavailable }
        if row.status == .withdrawn {
            guard row.editionID == nil else { throw Failure.storyUnavailable }
            return .withdrawn
        }
        guard let editionID = row.editionID,
              (row.status == .original) == (editionID == storyID) else {
            throw Failure.storyUnavailable
        }

        let editions: [WineStoryEdition] = try await client.from("wine_stories")
            .select(WineCatalogClient.storyFields)
            .eq("id", value: editionID)
            .limit(1)
            .execute().value

        try await validateOwner(record.ownerID)
        guard let edition = editions.first, edition.id == editionID else {
            throw Failure.storyUnavailable
        }
        return row.status == .original ? .original(edition) : .updated(edition)
    }

    private func client(for ownerID: UUID) async throws -> PostgrestClient {
        try Task.checkCancellation()
        let token = try await authentication.accessToken(for: ownerID)
        try Task.checkCancellation()
        return PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"],
            fetch: { try await Self.session.data(for: $0) },
            retryEnabled: false
        )
    }

    private func validateOwner(_ ownerID: UUID) async throws {
        guard await authentication.isCurrentOwner(ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
    }
}
