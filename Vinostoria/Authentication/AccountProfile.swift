import Foundation
import Supabase

struct AccountDisplayName: Equatable, Sendable {
    static let maxLength = 40
    static let metadataKey = "display_name"
    static let deviceStorageKey = "vinostoria.onboardingNickname"
    let value: String?

    var metadataValue: AnyJSON { value.map(AnyJSON.string) ?? .null }

    init?(_ input: String) {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= Self.maxLength,
              name.utf8.count <= 512,
              name.unicodeScalars.allSatisfy({
                  !CharacterSet.newlines.contains($0) && $0.properties.generalCategory != .control
              }) else { return nil }
        value = name.isEmpty ? nil : name
    }

    func matches(_ metadata: [String: AnyJSON]?) -> Bool {
        (metadata?[Self.metadataKey] ?? .null) == metadataValue
    }
}

struct AccountProfile: Equatable, Sendable {
    let displayName: String?
    let recordCount: Int
}

struct AccountProfileClient: Sendable {
    private struct ProfileUser: Decodable {
        let id: UUID
        let isAnonymous: Bool
        let userMetadata: [String: AnyJSON]?

        enum CodingKeys: String, CodingKey {
            case id
            case isAnonymous = "is_anonymous"
            case userMetadata = "user_metadata"
        }

        var owner: AuthOwner { AuthOwner(id: id, isAnonymous: isAnonymous) }
        var displayName: String? {
            guard case .string(let name)? = userMetadata?[AccountDisplayName.metadataKey] else { return nil }
            return AccountDisplayName(name)?.value
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    let configuration: SupabaseAuthConfiguration
    let accessToken: @Sendable (AuthOwner) async throws -> String
    let isCurrentOwner: @Sendable (AuthOwner) async -> Bool
    let refreshSession: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(configuration: SupabaseAuthConfiguration, authentication: SupabaseAuthenticationBackend) {
        self.init(
            configuration: configuration,
            accessToken: { try await authentication.profileAccessToken(for: $0) },
            isCurrentOwner: { await authentication.isCurrentProfileOwner($0) },
            refreshSession: { try await authentication.refreshProfileSession(for: $0, displayName: $1) },
            fetch: { try await Self.session.data(for: $0) }
        )
    }

    init(
        configuration: SupabaseAuthConfiguration,
        accessToken: @escaping @Sendable (AuthOwner) async throws -> String,
        isCurrentOwner: @escaping @Sendable (AuthOwner) async -> Bool,
        refreshSession: @escaping @Sendable (AuthOwner, AccountDisplayName) async throws -> Void,
        fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)
    ) {
        self.configuration = configuration
        self.accessToken = accessToken
        self.isCurrentOwner = isCurrentOwner
        self.refreshSession = refreshSession
        self.fetch = fetch
    }

    func load(_ owner: AuthOwner) async throws -> AccountProfile {
        guard !owner.isAnonymous else { throw AuthenticationFailure.ownerChanged }
        let headers = try await headers(for: owner)
        async let count = recordCount(owner, headers: headers)
        async let profileUser = user(owner, headers: headers)
        let profile = try await AccountProfile(displayName: profileUser.displayName, recordCount: count)
        try await validateOwner(owner)
        return profile
    }

    func saveDisplayName(_ owner: AuthOwner, _ displayName: AccountDisplayName) async throws {
        guard !owner.isAnonymous else { throw AuthenticationFailure.ownerChanged }
        let headers = try await headers(for: owner)
        let metadata = [AccountDisplayName.metadataKey: displayName.metadataValue]
        let body = try JSONEncoder().encode(UserAttributes(data: metadata))
        let updated = try await user(owner, headers: headers, body: body)
        guard displayName.matches(updated.userMetadata) else { throw AuthenticationFailure.serviceUnavailable }
        try await validateOwner(owner)
        try await refreshSession(owner, displayName)
        try await validateOwner(owner)
    }

    private func headers(for owner: AuthOwner) async throws -> [String: String] {
        try Task.checkCancellation()
        let bearer = try await accessToken(owner)
        try Task.checkCancellation()
        return ["apikey": configuration.publishableKey, "Authorization": "Bearer \(bearer)"]
    }

    private func user(_ owner: AuthOwner, headers: [String: String], body: Data? = nil) async throws -> ProfileUser {
        var request = URLRequest(url: configuration.url.appendingPathComponent("auth/v1/user"))
        request.allHTTPHeaderFields = headers
        request.httpMethod = body == nil ? "GET" : "PUT"
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await fetch(request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AuthenticationFailure.serviceUnavailable
        }
        let user = try JSONDecoder().decode(ProfileUser.self, from: data)
        guard user.owner == owner else { throw AuthenticationFailure.ownerChanged }
        return user
    }

    private func recordCount(_ owner: AuthOwner, headers: [String: String]) async throws -> Int {
        let client = PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: headers,
            fetch: fetch,
            retryEnabled: false
        )
        let response = try await client.from("wine_records")
            .select("id", head: true, count: .exact)
            .eq("user_id", value: owner.id)
            .execute()
        guard let count = response.count else { throw AuthenticationFailure.serviceUnavailable }
        return count
    }

    private func validateOwner(_ owner: AuthOwner) async throws {
        guard await isCurrentOwner(owner) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
    }
}
