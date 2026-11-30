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
    private let storage: ScopedSessionStorage
    private let urlSession: URLSession

    private var storageKey: String { "vinostoria-session-\(configuration.url.absoluteString)" }

    private lazy var client = SupabaseClient(
        supabaseURL: configuration.url,
        supabaseKey: configuration.publishableKey,
        options: SupabaseClientOptions(
            auth: .init(storage: storage, storageKey: storageKey),
            global: .init(session: urlSession)
        )
    )

    init(
        configuration: SupabaseAuthConfiguration,
        storage: any AuthLocalStorage = SessionKeychainStorage(),
        urlSession: URLSession = .shared
    ) {
        self.configuration = configuration
        self.storage = ScopedSessionStorage(underlying: storage)
        self.urlSession = urlSession
    }

    func currentOwner() async throws -> AuthOwner? {
        let previous = client.auth.currentSession
        do {
            return try persistedOwner(matching: try await client.auth.session, previous: previous)
        } catch AuthError.sessionMissing {
            if (try? storage.retrieve(key: storageKey) == nil) == true { return nil }
        } catch let error as AuthError where error.errorCode == .userNotFound {
            return try recoverDeletedOwner(previous)
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
        throw AuthenticationFailure.serviceUnavailable
    }

    func matchWineLabel(_ reading: WineLabelReading, ownerID: UUID) async throws -> [WineCatalogMatch] {
        guard let owner = try await currentOwner() else { throw AuthenticationFailure.ownerUnavailable }
        guard owner.id == ownerID else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
        let matches: [WineCatalogMatch] = try await client.functions.invoke(
            "identify-wine-label",
            options: .init(body: reading, timeoutInterval: 12)
        )
        guard client.auth.currentSession?.user.id == ownerID else { throw AuthenticationFailure.ownerChanged }
        return matches
    }

    func signOut(expectedOwnerID: UUID?) async throws {
        do {
            // Let the SDK migrate any older session format before checking the slot.
            _ = client.auth.currentSession
            guard let data = try storage.retrieve(key: storageKey) else { return }
            let session = try? JSONDecoder().decode(Session.self, from: data)
            if let expectedOwnerID {
                guard let session else { throw AuthenticationFailure.serviceUnavailable }
                guard session.user.id == expectedOwnerID else { throw AuthenticationFailure.ownerChanged }
            }
            if session != nil {
                // The SDK clears this device before requesting server revocation.
                try? await client.auth.signOut(scope: .local)
            } else {
                _ = try storage.remove(key: storageKey) { $0 == data }
            }
            guard try storage.retrieve(key: storageKey) == nil else {
                throw AuthenticationFailure.serviceUnavailable
            }
        } catch let failure as AuthenticationFailure {
            throw failure
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
    }

    func signInGuest() async throws -> AuthOwner {
        let previous = client.auth.currentSession
        do {
            let session = try await client.auth.signInAnonymously()
            guard session.user.isAnonymous else { throw AuthenticationFailure.serviceUnavailable }
            return try persistedOwner(matching: session, previous: previous)
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
    }

    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner {
        let previous = client.auth.currentSession
        do {
            let session = try await client.auth.signInWithIdToken(credentials: credentials(for: identity))
            guard !session.user.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
            return try persistedOwner(matching: session, previous: previous)
        } catch {
            throw appleFailure(error)
        }
    }

    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner {
        let previous = client.auth.currentSession
        do {
            let session = try await client.auth.linkIdentityWithIdToken(credentials: credentials(for: identity))
            return try linkedOwner(from: session, matching: ownerID, previous: previous)
        } catch {
            let failure = appleFailure(error)
            if let recovered = await recoverLinkedOwner(ownerID) {
                return recovered
            }
            throw failure
        }
    }

    private func recoverLinkedOwner(_ id: UUID) async -> AuthOwner? {
        guard let previous = client.auth.currentSession, previous.user.id == id,
              let user = try? await client.auth.user(),
              user.id == id, !user.isAnonymous,
              user.identities?.contains(where: { $0.provider == "apple" }) == true,
              let refreshed = try? await client.auth.refreshSession() else { return nil }

        return try? linkedOwner(from: refreshed, matching: id, previous: previous)
    }

    private func linkedOwner(from session: Session, matching id: UUID, previous: Session?) throws -> AuthOwner {
        let owner = AuthOwner(session.user)
        guard owner.id == id else { throw AuthenticationFailure.ownerChanged }
        guard !owner.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
        return try persistedOwner(matching: session, previous: previous)
    }

    private func persistedOwner(matching expected: Session, previous: Session?) throws -> AuthOwner {
        let owner = AuthOwner(expected.user)
        guard let persisted = client.auth.currentSession, !persisted.isExpired,
              AuthOwner(persisted.user) == owner else {
            throw AuthenticationFailure.serviceUnavailable
        }
        if persisted.hasSameTokens(as: expected) { return owner }

        // A concurrent rotation may have persisted newer tokens. An unchanged slot
        // can also mean that the SDK's Keychain write failed.
        guard persisted.expiresAt >= expected.expiresAt,
              previous.map({ !persisted.hasSameTokens(as: $0) }) ?? true else {
            throw AuthenticationFailure.serviceUnavailable
        }
        return owner
    }

    private func recoverDeletedOwner(_ previous: Session?) throws -> AuthOwner? {
        guard let previous else { throw AuthenticationFailure.serviceUnavailable }
        do {
            let removed = try storage.remove(key: storageKey) { data in
                guard let candidate = try? JSONDecoder().decode(Session.self, from: data) else { return false }
                return candidate.hasSameTokens(as: previous) && candidate.user.id == previous.user.id
            }
            if removed { return nil }
        } catch {
            throw AuthenticationFailure.serviceUnavailable
        }
        if let replacement = client.auth.currentSession,
           !replacement.isExpired, !replacement.hasSameTokens(as: previous) {
            return AuthOwner(replacement.user)
        }
        throw AuthenticationFailure.serviceUnavailable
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

private struct ScopedSessionStorage: AuthLocalStorage {
    private static let lock = NSLock()
    let underlying: any AuthLocalStorage

    func retrieve(key: String) throws -> Data? {
        try Self.lock.withLock { try underlying.retrieve(key: key) }
    }

    func store(key: String, value: Data) throws {
        try Self.lock.withLock { try underlying.store(key: key, value: value) }
    }

    func remove(key: String) throws {
        try Self.lock.withLock { try underlying.remove(key: key) }
    }

    func remove(key: String, ifMatching predicate: (Data) -> Bool) throws -> Bool {
        try Self.lock.withLock {
            guard let existing = try underlying.retrieve(key: key) else { return true }
            guard predicate(existing) else { return false }
            try underlying.remove(key: key)
            return try underlying.retrieve(key: key) == nil
        }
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

private extension Session {
    func hasSameTokens(as other: Self) -> Bool {
        accessToken == other.accessToken && refreshToken == other.refreshToken
    }
}

private struct UnconfiguredAuthenticationBackend: AuthenticationBackend {
    func currentOwner() async throws -> AuthOwner? { throw AuthenticationFailure.configurationUnavailable }
    func signInGuest() async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner { throw AuthenticationFailure.configurationUnavailable }
    func signOut(expectedOwnerID: UUID?) async throws { throw AuthenticationFailure.configurationUnavailable }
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

    func signOut(expectedOwnerID: UUID?) async throws {
        if let expectedOwnerID, let owner, owner.id != expectedOwnerID {
            throw AuthenticationFailure.ownerChanged
        }
        owner = nil
    }
}
#endif
