import XCTest
@testable import Vinostoria

final class AccountDeletionTests: XCTestCase {
    private let configuration = SupabaseAuthConfiguration(
        url: "https://example.com", publishableKey: "sb_publishable_example"
    )

    func testMemberDeletionSendsTheAppleCodeToTheEdgeFunction() async throws {
        let owner = AuthOwner(id: UUID(), isAnonymous: false)
        let client = try deletionClient(owner: owner) { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/functions/v1/delete-account")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer owner-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "sb_publishable_example")
            let body = try XCTUnwrap(request.httpBody)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(json["apple_authorization_code"] as? String, "apple-code")
            XCTAssertEqual(json["skip_apple_revocation"] as? Bool, false)
            return (200, #"{"apple_revocation":"revoked"}"#)
        }

        let outcome = try await client.delete(
            owner, request: AccountDeletionRequest(appleAuthorizationCode: "apple-code", skipAppleRevocation: false)
        )
        XCTAssertEqual(outcome, .revoked)
    }

    func testServerFailuresMapToWhatTheSheetCanOffer() async throws {
        let cases: [(Int, String, AccountDeletionFailure)] = [
            (409, "different_apple_account", .differentAppleAccount),
            (409, "apple_revocation_failed", .appleRevocationFailed),
            (409, "apple_reauthentication_required", .appleRevocationFailed),
            (401, "authentication_required", .unavailable),
            (502, "deletion_unavailable", .unavailable),
        ]
        let owner = AuthOwner(id: UUID(), isAnonymous: false)
        for (status, code, expected) in cases {
            let client = try deletionClient(owner: owner) { _ in (status, #"{"error":"\#(code)"}"#) }
            do {
                _ = try await client.delete(owner, request: .withoutApple)
                XCTFail("\(code) should fail")
            } catch {
                XCTAssertEqual(error as? AccountDeletionFailure, expected, code)
            }
        }
    }

    func testSessionDeletesOnlyTheConfirmedOwnerAndThenSignsOut() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let backend = TestAuthenticationBackend(current: guest)
        let session = AuthenticationSession(backend: backend)

        let outcome = try await session.deleteAccount(guest) { .notLinked }

        XCTAssertEqual(outcome, .notLinked)
        let signOuts = await backend.signOuts
        XCTAssertEqual(signOuts, 1)
        let current = try await backend.currentOwner()
        XCTAssertNil(current)
    }

    func testSessionRefusesToDeleteAfterTheOwnerChanged() async throws {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: AuthOwner(id: UUID(), isAnonymous: true))
        let session = AuthenticationSession(backend: backend)

        do {
            _ = try await session.deleteAccount(member) {
                XCTFail("Another owner's account must not be deleted.")
                return .revoked
            }
            XCTFail("Deletion should be refused")
        } catch {
            XCTAssertEqual(error as? AuthenticationFailure, .ownerChanged)
        }
        let signOuts = await backend.signOuts
        XCTAssertEqual(signOuts, 0)
    }

    func testFailedDeletionKeepsTheSession() async throws {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: member)
        let session = AuthenticationSession(backend: backend)

        do {
            _ = try await session.deleteAccount(member) { throw AccountDeletionFailure.differentAppleAccount }
            XCTFail("Deletion should fail")
        } catch {
            XCTAssertEqual(error as? AccountDeletionFailure, .differentAppleAccount)
        }
        let current = try await backend.currentOwner()
        XCTAssertEqual(current, member)
    }

    private func deletionClient(
        owner: AuthOwner,
        respond: @escaping @Sendable (URLRequest) throws -> (Int, String)
    ) throws -> AccountDeletionClient {
        let configuration = try XCTUnwrap(configuration)
        return AccountDeletionClient(
            configuration: configuration,
            accessToken: { expected in
                XCTAssertEqual(expected, owner)
                return "owner-token"
            },
            fetch: { request in
                let (status, body) = try respond(request)
                let url = try XCTUnwrap(request.url)
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: nil, headerFields: nil
                ))
                return (Data(body.utf8), response)
            }
        )
    }
}
