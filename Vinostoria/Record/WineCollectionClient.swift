import Foundation
import Supabase

struct WineCollectionQuery: Equatable, Sendable {
    var search = ""
    var regionID: UUID?
    var grape: String?
    var after: WineCollectionPage.Cursor?
}

struct WineCollectionPage: Sendable {
    struct Cursor: Equatable, Sendable {
        let createdAt: String
        let recordID: UUID
    }

    let records: [WineRecordDetail]
    let next: Cursor?
}

struct WineCollectionFilters: Decodable, Equatable, Sendable {
    struct Region: Decodable, Equatable, Identifiable, Sendable {
        let id: UUID
        let name: String
    }

    let regions: [Region]
    let grapes: [String]
}

struct WineCollectionClient: Sendable {
    private struct PageParameters: Encodable {
        let search: String
        let regionID: UUID?
        let grape: String?
        let createdAt: String?
        let recordID: UUID?
        let pageSize: Int

        enum CodingKeys: String, CodingKey {
            case search = "search_text"
            case regionID = "region_id"
            case grape = "grape_name"
            case createdAt = "cursor_created_at"
            case recordID = "cursor_record_id"
            case pageSize = "page_size"
        }
    }

    private struct CollectionRow: Decodable {
        let detail: WineRecordDetail
        let createdAt: String

        enum CodingKeys: String, CodingKey {
            case createdAt = "created_at"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            detail = try WineRecordDetail(from: decoder)
            createdAt = try values.decode(String.self, forKey: .createdAt)
        }
    }

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

    private static let pageSize = 24
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    func records(ownerID: UUID, query: WineCollectionQuery = .init()) async throws -> WineCollectionPage {
        let client = try await client(for: ownerID)
        let params = PageParameters(
            search: query.search,
            regionID: query.regionID,
            grape: query.grape,
            createdAt: query.after?.createdAt,
            recordID: query.after?.recordID,
            pageSize: Self.pageSize + 1
        )
        let rows: [CollectionRow] = try await client.rpc("wine_collection_records", params: params)
            .order("created_at", ascending: false)
            .order("id", ascending: false)
            .execute().value

        try await validateOwner(ownerID)
        guard rows.allSatisfy({ $0.detail.record.ownerID == ownerID }) else {
            throw AuthenticationFailure.ownerChanged
        }

        let page = rows.prefix(Self.pageSize)
        let next = rows.count > Self.pageSize
            ? page.last.map { WineCollectionPage.Cursor(createdAt: $0.createdAt, recordID: $0.detail.id) }
            : nil
        return WineCollectionPage(records: page.map(\.detail), next: next)
    }

    func filters(ownerID: UUID) async throws -> WineCollectionFilters {
        let client = try await client(for: ownerID)
        let filters: WineCollectionFilters = try await client.rpc("wine_collection_filters").execute().value
        try await validateOwner(ownerID)
        return filters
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
