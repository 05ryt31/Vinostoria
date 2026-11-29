import Foundation
import Security
import Supabase

struct SupabaseAuthConfiguration: Sendable {
    let url: URL
    let publishableKey: String

    init?(url: String, publishableKey: String) {
        guard var components = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/" else { return nil }

        #if DEBUG && targetEnvironment(simulator)
        let localSimulator = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        #else
        let localSimulator = false
        #endif
        guard components.scheme == "https" || (localSimulator && components.scheme == "http") else { return nil }

        let key = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPublishable = key.hasPrefix("sb_publishable_") && key.count > "sb_publishable_".count
        guard isPublishable || (localSimulator && Self.isLegacyAnonKey(key)) else { return nil }

        components.host = host
        components.path = ""
        guard let endpoint = components.url else { return nil }
        self.url = endpoint
        self.publishableKey = key
    }

    private static func isLegacyAnonKey(_ key: String) -> Bool {
        let jwt = key.split(separator: ".", omittingEmptySubsequences: false)
        guard jwt.count == 3, jwt.allSatisfy({ !$0.isEmpty }) else { return false }
        var payload = jwt[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONDecoder().decode(LegacyKeyClaims.self, from: data) else { return false }
        return claims.role == "anon"
    }

    private struct LegacyKeyClaims: Decodable {
        let role: String
    }
}

extension AuthenticationSession {
    static func configured() -> AuthenticationSession {
        let environment = ProcessInfo.processInfo.environment
        #if DEBUG && targetEnvironment(simulator)
        if environment["VINOSTORIA_GUEST_UI_TEST"] == "1" {
            return AuthenticationSession(backend: NavigationTestAuthenticationBackend())
        }
        #endif

        func setting(_ name: String) -> String {
            #if DEBUG && targetEnvironment(simulator)
            if let value = environment[name] { return value }
            #endif
            return Bundle.main.object(forInfoDictionaryKey: name) as? String ?? ""
        }

        guard let configuration = SupabaseAuthConfiguration(
            url: setting("VINOSTORIA_SUPABASE_URL"),
            publishableKey: setting("VINOSTORIA_SUPABASE_PUBLISHABLE_KEY")
        ) else {
            return AuthenticationSession(backend: UnconfiguredAuthenticationBackend())
        }
        return AuthenticationSession(backend: SupabaseAuthenticationBackend(configuration: configuration))
    }
}

actor SupabaseAuthenticationBackend: AuthenticationBackend {
    private let configuration: SupabaseAuthConfiguration
    private let storage: any AuthLocalStorage

    private var storageKey: String { "vinostoria-session-\(configuration.url.absoluteString)" }

    private lazy var client = SupabaseClient(
        supabaseURL: configuration.url,
        supabaseKey: configuration.publishableKey,
        options: SupabaseClientOptions(auth: .init(storage: storage, storageKey: storageKey))
    )

    init(configuration: SupabaseAuthConfiguration, storage: any AuthLocalStorage = SessionKeychainStorage()) {
        self.configuration = configuration
        self.storage = storage
    }

    func currentOwner() async throws -> AuthOwner? {
        do {
            return try persistedOwner(matching: try await client.auth.session)
        } catch AuthError.sessionMissing {
            do {
                if try storage.retrieve(key: storageKey) == nil { return nil }
            } catch {
                throw AuthenticationFailure.serviceUnavailable
            }
            throw AuthenticationFailure.serviceUnavailable
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
    }

    func signInGuest() async throws -> AuthOwner {
        do {
            let session = try await client.auth.signInAnonymously()
            guard session.user.isAnonymous else { throw AuthenticationFailure.serviceUnavailable }
            return try persistedOwner(matching: session)
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
    }

    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner {
        do {
            let session = try await client.auth.signInWithIdToken(credentials: credentials(for: identity))
            guard !session.user.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
            return try persistedOwner(matching: session)
        } catch {
            throw appleFailure(error)
        }
    }

    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner {
        do {
            let session = try await client.auth.linkIdentityWithIdToken(credentials: credentials(for: identity))
            return try linkedOwner(from: session, matching: ownerID)
        } catch {
            let failure = appleFailure(error)
            if let recovered = await recoverLinkedOwner(ownerID) {
                return recovered
            }
            throw failure
        }
    }

    private func recoverLinkedOwner(_ id: UUID) async -> AuthOwner? {
        guard client.auth.currentSession?.user.id == id,
              let user = try? await client.auth.user(),
              user.id == id, !user.isAnonymous,
              user.identities?.contains(where: { $0.provider == "apple" }) == true,
              let refreshed = try? await client.auth.refreshSession() else { return nil }

        return try? linkedOwner(from: refreshed, matching: id)
    }

    private func linkedOwner(from session: Session, matching id: UUID) throws -> AuthOwner {
        let owner = AuthOwner(session.user)
        guard owner.id == id else { throw AuthenticationFailure.ownerChanged }
        guard !owner.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
        return try persistedOwner(matching: session)
    }

    private func persistedOwner(matching expected: Session) throws -> AuthOwner {
        let owner = AuthOwner(expected.user)
        guard let persisted = client.auth.currentSession, !persisted.isExpired,
              AuthOwner(persisted.user) == owner,
              persisted.accessToken == expected.accessToken,
              persisted.refreshToken == expected.refreshToken else {
            throw AuthenticationFailure.serviceUnavailable
        }
        return owner
    }

    private func credentials(for identity: AppleIdentity) -> OpenIDConnectCredentials {
        OpenIDConnectCredentials(provider: .apple, idToken: identity.token, nonce: identity.nonce)
    }

    private func appleFailure(_ error: Error) -> AuthenticationFailure {
        if let failure = error as? AuthenticationFailure { return failure }
        if let error = error as? AuthError,
           [.identityAlreadyExists, .emailExists, .userAlreadyExists].contains(error.errorCode) {
            return .identityAlreadyLinked
        }
        return .appleAuthorizationFailed
    }
}

struct SessionKeychainStorage: AuthLocalStorage {
    private static let service = "supabase.gotrue.swift"
    private let storage = KeychainLocalStorage(service: Self.service)

    func retrieve(key: String) throws -> Data? {
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.service,
            kSecAttrAccount: key,
            kSecMatchLimit: kSecMatchLimitOne,
            kSecReturnData: kCFBooleanTrue as Any
        ] as CFDictionary
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        guard let data = result as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
        }
        return data
    }

    func store(key: String, value: Data) throws {
        try storage.store(key: key, value: value)
    }

    func remove(key: String) throws {
        try storage.remove(key: key)
    }
}

private extension AuthOwner {
    init(_ user: User) {
        self.init(id: user.id, isAnonymous: user.isAnonymous)
    }
}

private struct UnconfiguredAuthenticationBackend: AuthenticationBackend {
    func currentOwner() async throws -> AuthOwner? { throw AuthenticationFailure.configurationUnavailable }
    func signInGuest() async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
}

#if DEBUG && targetEnvironment(simulator)
private actor NavigationTestAuthenticationBackend: AuthenticationBackend {
    private var owner: AuthOwner?

    func currentOwner() async throws -> AuthOwner? { owner }

    func signInGuest() async throws -> AuthOwner {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        owner = guest
        return guest
    }

    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner {
        throw AuthenticationFailure.appleAuthorizationFailed
    }

    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner {
        throw AuthenticationFailure.appleAuthorizationFailed
    }
}
#endif
