import CryptoKit
import Supabase
import XCTest
@testable import Vinostoria

final class AuthenticationTests: XCTestCase {
    func testConcurrentScansShareTheGuestAndReuseIt() async throws {
        let backend = TestAuthenticationBackend()
        let authentication = AuthenticationSession(backend: backend)
        async let first = authentication.ownerForScan()
        async let second = authentication.ownerForScan()

        let (firstOwner, secondOwner) = try await (first, second)
        let nextOwner = try await authentication.ownerForScan()
        let signups = await backend.signups
        XCTAssertEqual(firstOwner, secondOwner)
        XCTAssertEqual(nextOwner, firstOwner)
        XCTAssertTrue(firstOwner.isAnonymous)
        XCTAssertEqual(signups, 1)
    }

    func testFailedSessionLookupDoesNotCreateANewGuest() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let backend = TestAuthenticationBackend(current: guest)
        await backend.failNextLookup()
        let authentication = AuthenticationSession(backend: backend)

        do {
            _ = try await authentication.ownerForScan()
            XCTFail("A failed lookup must be reported.")
        } catch TestAuthenticationBackend.Failure.network {
        }

        let owner = try await authentication.ownerForScan()
        let signups = await backend.signups
        XCTAssertEqual(owner, guest)
        XCTAssertEqual(signups, 0)
    }

    @MainActor
    func testCancelledPromptIgnoresItsCompletionAndKeepsTheDraft() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        let draft = "残しておきたい記録"
        var savedDrafts: [String] = []

        await gate.requestSave(ownerID: guest.id) { _ in savedDrafts.append(draft) }
        let first = try XCTUnwrap(gate.prompt?.id)
        gate.cancelPrompt(first)

        await gate.requestSave(ownerID: guest.id) { _ in savedDrafts.append(draft) }
        let retry = try XCTUnwrap(gate.prompt?.id)
        XCTAssertNotEqual(retry, first)

        await gate.authorize(first, with: .test)
        XCTAssertEqual(gate.prompt?.id, retry)
        XCTAssertTrue(savedDrafts.isEmpty)
        let owner = try await authentication.ownerForSave(guest.id)
        let links = await backend.links
        XCTAssertEqual(owner, guest)
        XCTAssertEqual(links, 0)
    }

    @MainActor
    func testLinkConflictKeepsGuestAndMatchingOwnerCanResumeOnce() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: guest.id, isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        var savedOwners: [UUID] = []

        await gate.requestSave(ownerID: guest.id) { savedOwners.append($0) }
        let prompt = try XCTUnwrap(gate.prompt?.id)
        await backend.failNextLink()
        await gate.authorize(prompt, with: .test)

        XCTAssertEqual(gate.prompt?.id, prompt)
        XCTAssertEqual(gate.failure, .identityAlreadyLinked)
        XCTAssertTrue(savedOwners.isEmpty)
        let original = try await authentication.ownerForSave(guest.id)
        XCTAssertEqual(original, guest)

        await backend.setLinkedOwner(member)
        async let first: Void = gate.authorize(prompt, with: .test)
        async let second: Void = gate.authorize(prompt, with: .test)
        _ = await (first, second)

        XCTAssertNil(gate.prompt)
        XCTAssertNil(gate.failure)
        XCTAssertEqual(savedOwners, [guest.id])
        let links = await backend.links
        XCTAssertEqual(links, 2)
    }

    @MainActor
    func testDifferentOwnerCannotSaveTheGuestDraft() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let stranger = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        await backend.setLinkedOwner(stranger)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        var saved = false

        await gate.requestSave(ownerID: guest.id) { _ in saved = true }
        let prompt = try XCTUnwrap(gate.prompt?.id)
        await gate.authorize(prompt, with: .test)

        XCTAssertFalse(saved)
        XCTAssertEqual(gate.failure, .ownerChanged)
        XCTAssertEqual(gate.prompt?.id, prompt)
    }

    func testAppleSignInCreatesAMemberOnlyWhenSignedOut() async throws {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend()
        await backend.setLinkedOwner(member)
        let authentication = AuthenticationSession(backend: backend)

        let newOwner = try await authentication.signInApple(.test)
        let scanOwner = try await authentication.ownerForScan()

        XCTAssertEqual(newOwner, member)
        XCTAssertEqual(scanOwner, member)
        let appleSignIns = await backend.appleSignIns
        let guestSignIns = await backend.signups
        XCTAssertEqual(appleSignIns, 1)
        XCTAssertEqual(guestSignIns, 0)
    }

    func testAppleSignInCannotReplaceAGuestOrAMember() async throws {
        for isAnonymous in [true, false] {
            let existing = AuthOwner(id: UUID(), isAnonymous: isAnonymous)
            let backend = TestAuthenticationBackend(current: existing)
            let authentication = AuthenticationSession(backend: backend)
            do {
                _ = try await authentication.signInApple(.test)
                XCTFail("Apple sign-in must preserve an active owner.")
            } catch let failure as AuthenticationFailure {
                XCTAssertEqual(failure, .ownerAlreadyActive)
            }

            let owner = try await authentication.currentOwner()
            let appleSignIns = await backend.appleSignIns
            XCTAssertEqual(owner, existing)
            XCTAssertEqual(appleSignIns, 0)
        }
    }

    func testMissingSessionDistinguishesMissingKeyFromUnreadableOrInvalidStorage() async throws {
        let configuration = try XCTUnwrap(SupabaseAuthConfiguration(
            url: "https://example.test", publishableKey: "sb_publishable_fixture"
        ))
        let empty = SupabaseAuthenticationBackend(configuration: configuration, storage: TestSessionStorage(contents: .absent))
        let owner = try await empty.currentOwner()
        XCTAssertNil(owner)

        for contents in [TestSessionStorage.Contents.malformed, .unreadable] {
            let backend = SupabaseAuthenticationBackend(
                configuration: configuration, storage: TestSessionStorage(contents: contents)
            )
            do {
                _ = try await backend.currentOwner()
                XCTFail("A session storage failure must not be treated as an empty Keychain.")
            } catch let failure as AuthenticationFailure {
                XCTAssertEqual(failure, .serviceUnavailable)
            }
        }
    }

    func testDefaultBackendTreatsAnEmptyKeychainAsSignedOut() async throws {
        let url = "https://\(UUID().uuidString.lowercased()).example.test"
        let configuration = try XCTUnwrap(SupabaseAuthConfiguration(
            url: url, publishableKey: "sb_publishable_fixture"
        ))
        let backend = SupabaseAuthenticationBackend(configuration: configuration)
        let owner = try await backend.currentOwner()
        XCTAssertNil(owner)
    }

    func testAppleChallengesUseDistinctNoncesAndHashTheirRawValue() throws {
        let first = try AppleSignInNonce.generate()
        let second = try AppleSignInNonce.generate()

        XCTAssertNotEqual(first.raw, second.raw)
        XCTAssertEqual(first.raw.utf8.count, 64)
        XCTAssertEqual(first.hashed, SHA256.hash(data: Data(first.raw.utf8)).map {
            String(format: "%02x", $0)
        }.joined())
    }

    func testOnlyPublishableCredentialsCanConfigureTheApp() throws {
        let serviceRolePayload = Data(#"{"role":"service_role"}"#.utf8).base64EncodedString()
        XCTAssertNil(SupabaseAuthConfiguration(
            url: "https://example.test", publishableKey: "sb_secret_fixture"
        ))
        XCTAssertNil(SupabaseAuthConfiguration(
            url: "http://127.0.0.1:55321", publishableKey: "header.\(serviceRolePayload).signature"
        ))
        XCTAssertNil(SupabaseAuthConfiguration(
            url: "http://example.test", publishableKey: "sb_publishable_fixture"
        ))

        let config = try XCTUnwrap(SupabaseAuthConfiguration(
            url: "https://example.test/", publishableKey: "sb_publishable_fixture"
        ))
        XCTAssertEqual(config.url.absoluteString, "https://example.test")
    }

    @MainActor
    func testLinkedOwnerCanSaveWithoutPresentingApple() async {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: member)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        var savedOwners: [UUID] = []

        await gate.requestSave(ownerID: member.id) { savedOwners.append($0) }

        XCTAssertNil(gate.prompt)
        XCTAssertEqual(savedOwners, [member.id])
        let links = await backend.links
        XCTAssertEqual(links, 0)
    }
}

private extension AppleIdentity {
    static let test = Self(token: "fixture", nonce: "fixture")
}

private actor TestAuthenticationBackend: AuthenticationBackend {
    enum Failure: Error {
        case network
    }

    private var current: AuthOwner?
    private var linkedOwner: AuthOwner?
    private var lookupFails = false
    private var linkFails = false
    private(set) var signups = 0
    private(set) var links = 0
    private(set) var appleSignIns = 0

    init(current: AuthOwner? = nil) {
        self.current = current
    }

    func currentOwner() async throws -> AuthOwner? {
        if lookupFails {
            lookupFails = false
            throw Failure.network
        }
        return current
    }

    func signInGuest() async throws -> AuthOwner {
        signups += 1
        await Task.yield()
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        current = guest
        return guest
    }

    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner {
        appleSignIns += 1
        guard let linkedOwner else { throw Failure.network }
        current = linkedOwner
        return linkedOwner
    }

    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner {
        links += 1
        if linkFails {
            linkFails = false
            throw AuthenticationFailure.identityAlreadyLinked
        }
        await Task.yield()
        guard let linkedOwner else { throw Failure.network }
        current = linkedOwner
        return linkedOwner
    }

    func failNextLookup() {
        lookupFails = true
    }

    func failNextLink() {
        linkFails = true
    }

    func setLinkedOwner(_ owner: AuthOwner) {
        linkedOwner = owner
    }
}

private struct TestSessionStorage: AuthLocalStorage {
    enum Contents {
        case absent
        case malformed
        case unreadable
    }

    enum StorageError: Error { case unreadable }

    let contents: Contents

    func store(key: String, value: Data) throws {}

    func retrieve(key: String) throws -> Data? {
        guard key == "vinostoria-session-https://example.test" else { return nil }
        switch contents {
        case .absent: return nil
        case .malformed: return Data([0xFA])
        case .unreadable: throw StorageError.unreadable
        }
    }

    func remove(key: String) throws {}
}
