import Foundation
import Supabase
import XCTest
@testable import Vinostoria

@MainActor
final class SupabaseSessionRecoveryTests: XCTestCase {
    func testRevokedTokenAndDeletedUserReturnToSignedOut() async throws {
        for code in ["refresh_token_not_found", "user_not_found"] {
            let fixture = try Fixture(session: makeSession(expiryOffset: -60)) { _ in
                .response(status: 400, body: Data(#"{"code":"\#(code)","msg":"Rejected fixture session"}"#.utf8))
            }
            defer { fixture.close() }
            let owner = try await fixture.backend.currentOwner()
            XCTAssertNil(owner, code)
            XCTAssertNil(fixture.storage.value(for: fixture.storageKey), code)
        }
    }

    func testDeletedGuestCanStartTheNextScanOnLocalSupabase() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let rawURL = environment["VINOSTORIA_RECOVERY_TEST_URL"],
              let url = URL(string: rawURL), url.scheme == "http", url.host == "127.0.0.1",
              let publishableKey = environment["VINOSTORIA_RECOVERY_TEST_KEY"],
              let serviceRole = environment["VINOSTORIA_RECOVERY_TEST_SERVICE_ROLE"],
              serviceRole.split(separator: ".").count == 3, serviceRole != publishableKey else {
            throw XCTSkip("Configure a disposable local Supabase to test deletion and a real refresh.")
        }
        let configuration = try XCTUnwrap(SupabaseAuthConfiguration(url: rawURL, publishableKey: publishableKey))
        let bootstrap = SupabaseClient(
            supabaseURL: url,
            supabaseKey: publishableKey,
            options: .init(auth: .init(storage: RecoveryStorage(), autoRefreshToken: false))
        )
        let administrator = SupabaseClient(
            supabaseURL: url,
            supabaseKey: serviceRole,
            options: .init(auth: .init(storage: RecoveryStorage(), autoRefreshToken: false))
        )
        let removed = try await bootstrap.auth.signInAnonymously()
        XCTAssertTrue(removed.user.isAnonymous)
        try await administrator.auth.admin.deleteUser(id: removed.user.id)

        let expired = Session(
            accessToken: removed.accessToken,
            tokenType: removed.tokenType,
            expiresIn: -60,
            expiresAt: Date().timeIntervalSince1970 - 60,
            refreshToken: removed.refreshToken,
            user: removed.user
        )
        let storage = RecoveryStorage()
        let key = "vinostoria-session-\(configuration.url.absoluteString)"
        try storage.store(key: key, value: JSONEncoder().encode(expired))
        let backend = SupabaseAuthenticationBackend(configuration: configuration, storage: storage)
        let authentication = AuthenticationSession(backend: backend)

        let recovered = try await authentication.currentOwner()
        XCTAssertNil(recovered)
        XCTAssertNil(storage.value(for: key))
        let replacement = try await authentication.ownerForScan()
        addTeardownBlock { try await administrator.auth.admin.deleteUser(id: replacement.id) }
        XCTAssertTrue(replacement.isAnonymous)
        XCTAssertNotEqual(replacement.id, removed.user.id)
        let persisted = try await authentication.currentOwner()
        XCTAssertEqual(persisted, replacement)
    }

    func testConnectionFailureKeepsTheStoredSession() async throws {
        let cached = makeSession(expiryOffset: -60)
        let fixture = try Fixture(session: cached) { _ in
            .failure(.notConnectedToInternet)
        }
        defer { fixture.close() }

        do {
            _ = try await fixture.backend.currentOwner()
            XCTFail("The failed refresh should be reported.")
        } catch let failure as AuthenticationFailure {
            XCTAssertEqual(failure, .serviceUnavailable)
        }
        XCTAssertEqual(try fixture.storedSession(), cached)
    }

    func testLocalSignOutRemovesOnlyThisSessionWhenOffline() async throws {
        let session = makeSession()
        let fixture = try Fixture(session: session) { _ in
            .failure(.notConnectedToInternet)
        }
        defer { fixture.close() }
        let anotherSession = try JSONEncoder().encode(makeSession())
        try fixture.storage.store(key: "another-account", value: anotherSession)

        try await fixture.backend.signOut(expectedOwnerID: session.user.id)

        let owner = try await fixture.backend.currentOwner()
        XCTAssertNil(owner)
        XCTAssertNil(fixture.storage.value(for: fixture.storageKey))
        XCTAssertEqual(fixture.storage.value(for: "another-account"), anotherSession)
        XCTAssertTrue(fixture.requests.values.contains { url in
            url.path.hasSuffix("/logout") && URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.contains(URLQueryItem(name: "scope", value: "local")) == true
        })
    }

    func testExplicitSignOutClearsUndecodableSession() async throws {
        let fixture = try Fixture { _ in .failure(.notConnectedToInternet) }
        defer { fixture.close() }
        try fixture.storage.store(key: fixture.storageKey, value: Data("corrupt".utf8))

        try await fixture.backend.signOut(expectedOwnerID: nil)

        let owner = try await fixture.backend.currentOwner()
        XCTAssertNil(owner)
        XCTAssertNil(fixture.storage.value(for: fixture.storageKey))
        XCTAssertTrue(fixture.requests.values.isEmpty)
    }

    func testStaleSignOutKeepsTheCurrentOwner() async throws {
        let session = makeSession()
        let fixture = try Fixture(session: session) { _ in .failure(.notConnectedToInternet) }
        defer { fixture.close() }

        do {
            try await fixture.backend.signOut(expectedOwnerID: UUID())
            XCTFail("An earlier sign-out confirmation must not clear a different account.")
        } catch let failure as AuthenticationFailure {
            XCTAssertEqual(failure, .ownerChanged)
        }
        XCTAssertEqual(try fixture.storedSession(), session)
        XCTAssertTrue(fixture.requests.values.isEmpty)
    }

    func testLocalSignOutReportsWhenStorageDidNotClear() async throws {
        let session = makeSession()
        let fixture = try Fixture(session: session) { _ in .response(status: 204, body: Data()) }
        defer { fixture.close() }
        fixture.storage.refuseDeletion = true

        do {
            try await fixture.backend.signOut(expectedOwnerID: session.user.id)
            XCTFail("Sign-out should verify that the SDK cleared the session slot.")
        } catch let failure as AuthenticationFailure {
            XCTAssertEqual(failure, .serviceUnavailable)
        }
        XCTAssertEqual(try fixture.storedSession(), session)
    }

    func testFailedWriteCannotPassOnAnUnchangedSameOwnerSession() async throws {
        let original = makeSession()
        let returned = makeSession(owner: original.user, token: "new", expiryOffset: 180)
        let body = try AuthClient.Configuration.jsonEncoder.encode(returned)
        let fixture = try Fixture(session: original) { _ in .response(status: 200, body: body) }
        defer { fixture.close() }
        fixture.storage.onWrite = { _ in throw URLError(.cannotWriteToFile) }

        do {
            _ = try await fixture.backend.signInApple(AppleIdentity(token: "apple", nonce: "nonce", appleUserID: "fixture"))
            XCTFail("Prior same-owner credentials are not evidence the sign-in was persisted.")
        } catch let failure as AuthenticationFailure {
            XCTAssertEqual(failure, .serviceUnavailable)
        }
        XCTAssertEqual(try fixture.storedSession(), original)
    }

    func testNewerPersistedTokensForTheSameOwnerAreAccepted() async throws {
        let original = makeSession()
        let returned = makeSession(owner: original.user, token: "new")
        let rotated = makeSession(owner: original.user, token: "rotated", expiryOffset: 1_200)
        let body = try AuthClient.Configuration.jsonEncoder.encode(returned)
        let rotatedBytes = try JSONEncoder().encode(rotated)
        let fixture = try Fixture(session: original) { _ in .response(status: 200, body: body) }
        defer { fixture.close() }
        fixture.storage.onWrite = { _ in rotatedBytes }

        let owner = try await fixture.backend.signInApple(AppleIdentity(token: "apple", nonce: "nonce", appleUserID: "fixture"))

        XCTAssertEqual(owner, AuthOwner(id: original.user.id, isAnonymous: false))
        XCTAssertEqual(try fixture.storedSession(), rotated)
    }

    func testProfileRefreshPersistsSetAndClearedNamesInTheSDKSession() async throws {
        let edits: [(String?, String?)] = [(nil, "美咲"), ("美咲", nil)]
        for (previousName, newName) in edits {
            var user = makeSession().user
            user.userMetadata["full_name"] = .string("Apple Name")
            user.userMetadata["display_name"] = previousName.map(AnyJSON.string)
            let original = makeSession(owner: user)
            user.userMetadata["display_name"] = newName.map(AnyJSON.string)
            let remote = makeSession(owner: user, token: "refreshed")
            let responseBody = try AuthClient.Configuration.jsonEncoder.encode(remote)
            let fixture = try Fixture(session: original) { request in
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.url?.path, "/auth/v1/token")
                XCTAssertEqual(request.url?.query, "grant_type=refresh_token")
                return .response(status: 200, body: responseBody)
            }
            defer { fixture.close() }
            let owner = AuthOwner(id: user.id, isAnonymous: false)
            let otherOwner = AuthOwner(id: UUID(), isAnonymous: false)
            let edit = try XCTUnwrap(AccountDisplayName(newName ?? ""))

            do {
                try await fixture.backend.refreshProfileSession(for: otherOwner, displayName: edit)
                XCTFail("Refreshing a stale profile must not target the current owner.")
            } catch AuthenticationFailure.ownerChanged {
            }
            XCTAssertTrue(fixture.requests.values.isEmpty)

            try await fixture.backend.refreshProfileSession(for: owner, displayName: edit)
            let persisted = try XCTUnwrap(fixture.storedSession())
            XCTAssertEqual(persisted.user.id, owner.id)
            XCTAssertEqual(persisted.user.userMetadata["display_name"], newName.map(AnyJSON.string))
            XCTAssertEqual(persisted.user.userMetadata["full_name"], .string("Apple Name"))
            XCTAssertEqual(persisted.refreshToken, remote.refreshToken)
            XCTAssertEqual(fixture.requests.values.count, 1)
        }
    }

    private func makeSession(
        owner: User? = nil,
        token: String = "original",
        expiryOffset: TimeInterval = 600
    ) -> Session {
        let now = Date()
        let user = owner ?? User(
            id: UUID(), appMetadata: [:], userMetadata: [:], aud: "authenticated",
            createdAt: now, updatedAt: now
        )
        return Session(
            accessToken: "access-\(token)", tokenType: "bearer", expiresIn: expiryOffset,
            expiresAt: now.timeIntervalSince1970 + expiryOffset, refreshToken: "refresh-\(token)", user: user
        )
    }

    private struct Fixture {
        let storage = RecoveryStorage()
        let requests = RecordedRequests()
        let backend: SupabaseAuthenticationBackend
        let storageKey: String
        private let urlSession: URLSession
        private let host: String

        init(
            session: Session? = nil,
            reply: @escaping @Sendable (URLRequest) -> RecoveryURLProtocol.Reply
        ) throws {
            host = "\(UUID().uuidString.lowercased()).example.test"
            let configuration = try XCTUnwrap(SupabaseAuthConfiguration(
                url: "https://\(host)", publishableKey: "sb_publishable_fixture"
            ))
            storageKey = "vinostoria-session-\(configuration.url.absoluteString)"
            if let session { try storage.store(key: storageKey, value: JSONEncoder().encode(session)) }
            let network = URLSessionConfiguration.ephemeral
            network.protocolClasses = [RecoveryURLProtocol.self]
            urlSession = URLSession(configuration: network)
            backend = SupabaseAuthenticationBackend(
                configuration: configuration, storage: storage, urlSession: urlSession
            )
            let requests = self.requests
            RecoveryURLProtocol.setHandler(for: host) { request in
                if let url = request.url { requests.append(url) }
                return reply(request)
            }
        }

        func storedSession() throws -> Session? {
            try storage.value(for: storageKey).map { try JSONDecoder().decode(Session.self, from: $0) }
        }

        func close() {
            urlSession.invalidateAndCancel()
            RecoveryURLProtocol.setHandler(for: host, nil)
        }
    }
}

private final class RecoveryStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var contents: [String: Data] = [:]
    private var transform: (@Sendable (Data) throws -> Data)?
    private var rejectsDeletion = false

    var onWrite: (@Sendable (Data) throws -> Data)? {
        get { lock.withLock { transform } }
        set { lock.withLock { transform = newValue } }
    }

    var refuseDeletion: Bool {
        get { lock.withLock { rejectsDeletion } }
        set { lock.withLock { rejectsDeletion = newValue } }
    }

    func value(for key: String) -> Data? { lock.withLock { contents[key] } }
    func retrieve(key: String) throws -> Data? { value(for: key) }

    func store(key: String, value: Data) throws {
        try lock.withLock { contents[key] = try transform?(value) ?? value }
    }

    func remove(key: String) throws {
        try lock.withLock {
            if rejectsDeletion { throw URLError(.cannotRemoveFile) }
            contents[key] = nil
        }
    }
}

private final class RecordedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    var values: [URL] { lock.withLock { urls } }
    func append(_ url: URL) { lock.withLock { urls.append(url) } }
}

private final class RecoveryURLProtocol: URLProtocol, @unchecked Sendable {
    enum Reply {
        case response(status: Int, body: Data)
        case failure(URLError.Code)
    }

    private final class Registry: @unchecked Sendable {
        let lock = NSLock()
        var handlers: [String: @Sendable (URLRequest) -> Reply] = [:]
    }

    private static let registry = Registry()

    static func setHandler(for host: String, _ handler: (@Sendable (URLRequest) -> Reply)?) {
        registry.lock.withLock { registry.handlers[host] = handler }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let host = url.host,
              let handler = Self.registry.lock.withLock({ Self.registry.handlers[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        switch handler(request) {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .response(let status, let body):
            guard let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json", "X-Supabase-Api-Version": "2024-01-01"]
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
