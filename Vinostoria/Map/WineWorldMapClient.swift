import Foundation
import Supabase

struct VisitedWineCountry: Decodable, Hashable, Identifiable, Sendable {
    let code: String
    let name: String
    let recordCount: Int
    let regions: [VisitedWineRegion]
    private let subregions: [VisitedWineRegion]?

    var id: String { code }

    init(code: String, name: String, recordCount: Int, regions: [VisitedWineRegion], subregions: [VisitedWineRegion] = []) {
        self.code = code
        self.name = name
        self.recordCount = recordCount
        self.regions = regions
        self.subregions = subregions
    }

    func region(id: UUID) -> VisitedWineRegion? {
        regions.first { $0.id == id } ?? subregions?.first { $0.id == id }
    }

    func children(of region: VisitedWineRegion) -> [VisitedWineRegion] {
        subregions?.filter { $0.parentRegionID == region.id } ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case code, name, regions, subregions
        case recordCount = "record_count"
    }
}

struct VisitedWineRegion: Decodable, Hashable, Identifiable, Sendable {
    struct MapLocation: Decodable, Hashable, Sendable {
        let latitude: Double
        let longitude: Double
        let sourceURL: String

        private enum CodingKeys: String, CodingKey {
            case latitude, longitude
            case sourceURL = "source_url"
        }
    }

    let id: UUID
    let name: String
    let recordCount: Int
    let parentRegionID: UUID?
    let slug: String?
    let mapLocation: MapLocation?

    init(id: UUID, name: String, recordCount: Int, parentRegionID: UUID? = nil, slug: String? = nil,
         mapLocation: MapLocation? = nil) {
        self.id = id
        self.name = name
        self.recordCount = recordCount
        self.parentRegionID = parentRegionID
        self.slug = slug
        self.mapLocation = mapLocation
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, slug
        case mapLocation = "map_location"
        case recordCount = "record_count"
        case parentRegionID = "parent_region_id"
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

    func records(in region: VisitedWineRegion, ownerID: UUID, offset: Int) async throws -> [WineRecordDetail] {
        let client = try await client(ownerID: ownerID)
        let query: PostgrestFilterBuilder
        if region.parentRegionID == nil {
            query = client.from("wine_record_details").select().eq("principal_region_id", value: region.id)
        } else {
            query = try client.rpc("wine_map_region_records", params: ["region_id": region.id], get: true)
        }
        let records: [WineRecordDetail] = try await query
            .eq("user_id", value: ownerID)
            .order("tasted_on", ascending: false)
            .order("created_at", ascending: false)
            .order("id", ascending: false)
            .range(from: offset, to: offset + Self.pageSize - 1)
            .execute().value
        try await validateOwner(ownerID)
        guard records.allSatisfy({ $0.record.ownerID == ownerID }) else {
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
