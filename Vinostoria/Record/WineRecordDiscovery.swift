import Foundation
import Supabase

struct WineRecordDiscovery: Decodable, Equatable, Sendable {
    struct Connection: Decodable, Equatable, Sendable {
        enum Kind: String, Decodable, Sendable {
            case sameCuvee
            case sameGrape
            case sameRegion
        }

        struct Difference: Decodable, Equatable, Sendable {
            enum Kind: String, Decodable, Sendable {
                case vintage
                case region
            }

            let kind: Kind
            let previous: String
            let current: String
        }

        let recordID: UUID
        let cuveeID: UUID?
        let photoPath: String
        let tastedOn: String
        let producer: String
        let wineName: String
        let harvestYear: Int?
        let kind: Kind
        let commonName: String?
        let difference: Difference?

        enum CodingKeys: String, CodingKey {
            case producer, kind, difference
            case recordID = "record_id"
            case cuveeID = "cuvee_id"
            case photoPath = "photo_path"
            case tastedOn = "tasted_on"
            case wineName = "wine_name"
            case harvestYear = "harvest_year"
            case commonName = "common_name"
        }
    }

    struct Country: Decodable, Equatable, Sendable {
        let code: String
        let name: String
    }

    struct Region: Decodable, Equatable, Sendable {
        let id: UUID
        let countryCode: String
        let name: String

        enum CodingKeys: String, CodingKey {
            case id, name
            case countryCode = "country_code"
        }
    }

    let isFirstRecord: Bool
    let connection: Connection?
    let newCountry: Country?
    let newRegion: Region?

    enum CodingKeys: String, CodingKey {
        case connection
        case isFirstRecord = "is_first_record"
        case newCountry = "new_country"
        case newRegion = "new_region"
    }
}

struct WineRecordDiscoveryClient: Sendable {
    enum Failure: Error {
        case recordUnavailable
    }

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend
    private let catalogPhotos = CatalogBottlePhotoCache()
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    func discover(_ record: WineRecord) async throws -> WineRecordDiscovery {
        let headers = try await authorizationHeaders(for: record.ownerID)
        let client = PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: headers,
            fetch: { try await Self.session.data(for: $0) },
            retryEnabled: false
        )
        let result: WineRecordDiscovery? = try await client
            .rpc("wine_record_discovery", params: ["record_id": record.id])
            .execute()
            .value

        try await validateOwner(record.ownerID)
        guard let result else { throw Failure.recordUnavailable }
        return result
    }

    func photo(path: String, ownerID: UUID) async throws -> Data {
        guard let pathOwnerID = BottlePhotoStorage.ownerID(for: path) else {
            throw BottlePhotoStorage.AccessError.invalidPath
        }
        guard pathOwnerID == ownerID else { throw BottlePhotoStorage.AccessError.ownerMismatch }

        let headers = try await authorizationHeaders(for: ownerID)
        return try await download(bucket: "bottle-photos", path: path, headers: headers, ownerID: ownerID)
    }

    func catalogPhoto(cuveeID: UUID, ownerID: UUID) async throws -> Data {
        let headers = try await authorizationHeaders(for: ownerID)
        let path = "\(cuveeID.uuidString.lowercased()).png"
        let bytes = try await catalogPhotos.load(cuveeID: cuveeID, ownerID: ownerID) {
            do {
                return try await download(bucket: "catalog-images", path: path, headers: headers, ownerID: ownerID)
            } catch let error as StorageError {
                try await validateOwner(ownerID)
                throw error
            }
        }
        try await validateOwner(ownerID)
        return bytes
    }

    private func download(bucket: String, path: String, headers: [String: String], ownerID: UUID) async throws -> Data {
        let client = SupabaseStorageClient(configuration: .init(
            url: configuration.url.appendingPathComponent("storage/v1"),
            headers: headers,
            session: .init(session: Self.session),
            logger: nil
        ))
        let bytes = try await client.from(bucket).download(path: path)
        try await validateOwner(ownerID)
        return bytes
    }

    private func authorizationHeaders(for ownerID: UUID) async throws -> [String: String] {
        try Task.checkCancellation()
        let token = try await authentication.accessToken(for: ownerID)
        try Task.checkCancellation()
        return ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"]
    }

    private func validateOwner(_ ownerID: UUID) async throws {
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
    }
}

actor CatalogBottlePhotoCache {
    private struct RequestKey: Hashable {
        let cuveeID: UUID
        let ownerID: UUID
    }

    private final class Entry {
        let result: Result<Data, StorageError>
        let expiresAt: Date

        init(_ result: Result<Data, StorageError>, expiresAt: Date) {
            self.result = result
            self.expiresAt = expiresAt
        }
    }

    private let entries = NSCache<NSUUID, Entry>()
    private var inFlight: [RequestKey: Task<Data, Error>] = [:]

    init() {
        entries.countLimit = 512
        entries.totalCostLimit = 16 * 1024 * 1024
    }

    func load(
        cuveeID: UUID,
        ownerID: UUID,
        now: Date = .now,
        fetch: @escaping @Sendable () async throws -> Data
    ) async throws -> Data {
        try Task.checkCancellation()
        let key = cuveeID as NSUUID
        if let cached = entries.object(forKey: key) {
            if now < cached.expiresAt { return try cached.result.get() }
            entries.removeObject(forKey: key)
        }

        let requestKey = RequestKey(cuveeID: cuveeID, ownerID: ownerID)
        if let pending = inFlight[requestKey] { return try await pending.value }
        let request = Task { try await fetch() }
        inFlight[requestKey] = request
        defer { inFlight.removeValue(forKey: requestKey) }

        do {
            let bytes = try await request.value
            let entry = Entry(.success(bytes), expiresAt: now.addingTimeInterval(15 * 60))
            entries.setObject(entry, forKey: key, cost: bytes.count)
            return bytes
        } catch let error as StorageError where error.statusCode == "404" {
            let entry = Entry(.failure(error), expiresAt: now.addingTimeInterval(5 * 60))
            entries.setObject(entry, forKey: key)
            throw error
        }
    }
}
