import Foundation

enum AppleRevocationOutcome: String, Decodable, Sendable {
    case notLinked = "not_linked"
    case revoked
    case skipped
}

struct AccountDeletionRequest: Encodable, Sendable {
    let appleAuthorizationCode: String?
    let skipAppleRevocation: Bool

    static let withoutApple = Self(appleAuthorizationCode: nil, skipAppleRevocation: false)

    enum CodingKeys: String, CodingKey {
        case appleAuthorizationCode = "apple_authorization_code"
        case skipAppleRevocation = "skip_apple_revocation"
    }
}

enum AccountDeletionFailure: Error, Equatable {
    case differentAppleAccount
    case appleRevocationFailed
    case unavailable

    init(status: Int, code: String?) {
        switch (status, code) {
        case (409, "different_apple_account"): self = .differentAppleAccount
        case (409, "apple_revocation_failed"), (409, "apple_reauthentication_required"):
            self = .appleRevocationFailed
        default: self = .unavailable
        }
    }

    var message: String {
        switch self {
        case .differentAppleAccount:
            "Vinostoriaに登録したAppleアカウントで、もう一度お試しください。"
        case .appleRevocationFailed:
            "Apple連携を取り消せませんでした。"
        case .unavailable:
            "アカウントを削除できませんでした。接続を確認して、もう一度お試しください。"
        }
    }
}

/// Calls the delete-account Edge Function (concept.md §5.1, Issue #55).
struct AccountDeletionClient: Sendable {
    private struct Receipt: Decodable {
        let appleRevocation: AppleRevocationOutcome

        enum CodingKeys: String, CodingKey {
            case appleRevocation = "apple_revocation"
        }
    }

    private struct ErrorBody: Decodable {
        let error: String
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration)
    }()

    let configuration: SupabaseAuthConfiguration
    let accessToken: @Sendable (AuthOwner) async throws -> String
    let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(configuration: SupabaseAuthConfiguration, authentication: SupabaseAuthenticationBackend) {
        self.init(
            configuration: configuration,
            accessToken: { try await authentication.profileAccessToken(for: $0) },
            fetch: { try await Self.session.data(for: $0) }
        )
    }

    init(
        configuration: SupabaseAuthConfiguration,
        accessToken: @escaping @Sendable (AuthOwner) async throws -> String,
        fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)
    ) {
        self.configuration = configuration
        self.accessToken = accessToken
        self.fetch = fetch
    }

    func delete(_ owner: AuthOwner, request: AccountDeletionRequest) async throws -> AppleRevocationOutcome {
        var urlRequest = URLRequest(url: configuration.url.appendingPathComponent("functions/v1/delete-account"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
        urlRequest.setValue("Bearer \(try await accessToken(owner))", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await fetch(urlRequest)
        } catch {
            throw AccountDeletionFailure.unavailable
        }
        guard let http = response as? HTTPURLResponse else { throw AccountDeletionFailure.unavailable }
        guard http.statusCode == 200 else {
            let code = try? JSONDecoder().decode(ErrorBody.self, from: data).error
            throw AccountDeletionFailure(status: http.statusCode, code: code)
        }
        guard let receipt = try? JSONDecoder().decode(Receipt.self, from: data) else {
            throw AccountDeletionFailure.unavailable
        }
        return receipt.appleRevocation
    }
}
