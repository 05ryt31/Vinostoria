import Foundation
import Supabase

struct VisitedWineCountry: Decodable, Hashable, Identifiable, Sendable {
    let code: String
    let name: String
    let recordCount: Int
    let regions: [VisitedWineRegion]

    var id: String { code }

    private enum CodingKeys: String, CodingKey {
        case code, name, regions
        case recordCount = "record_count"
    }
}

struct VisitedWineRegion: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let recordCount: Int

    private enum CodingKeys: String, CodingKey {
        case id, name
        case recordCount = "record_count"
    }
}

struct WineWorldMapClient: Sendable {
    static let pageSize = 24

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

    func progress(ownerID: UUID) async throws -> [VisitedWineCountry] {
        let client = try await client(ownerID: ownerID)
        let countries: [VisitedWineCountry] = try await client.rpc("wine_map_progress").execute().value
        try await validateOwner(ownerID)
        return countries
    }

    func records(regionID: UUID, ownerID: UUID, offset: Int) async throws -> [WineRecordDetail] {
        let client = try await client(ownerID: ownerID)
        let records: [WineRecordDetail] = try await client.from("wine_record_details")
            .select()
            .eq("user_id", value: ownerID)
            .eq("principal_region_id", value: regionID)
            .order("tasted_on", ascending: false)
            .order("created_at", ascending: false)
            .order("id", ascending: false)
            .range(from: offset, to: offset + Self.pageSize - 1)
            .execute().value
        try await validateOwner(ownerID)
        guard records.allSatisfy({ $0.record.ownerID == ownerID && $0.principalRegionID == regionID }) else {
            throw WineRecordDetailClient.Failure.recordUnavailable
        }
        return records
    }

    private func client(ownerID: UUID) async throws -> PostgrestClient {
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
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
    }
}
