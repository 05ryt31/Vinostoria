import CryptoKit
import Supabase
import XCTest
@testable import Vinostoria

final class AuthenticationTests: XCTestCase {
    @MainActor
    func testBadgeRevealIsOncePerBadgeAcrossReadingAndSaving() {
        let history = StoryAchievement().badgeReveals

        XCTAssertEqual(history.consume([2]), [2])
        XCTAssertEqual(history.consume([1, 2, 6, 6]), [1, 6])
        XCTAssertTrue(history.consume([1, 2, 6]).isEmpty)
        XCTAssertTrue(history.consume([]).isEmpty)
    }

    @MainActor
    func testCompletedStoryFollowsSavedRecordAndKeepsTheNewOwnersResult() async {
        let guestID = UUID()
        let memberID = UUID()
        let editionID = UUID()
        let guestRead = StoryReadRequest(ownerID: guestID, storyID: editionID, vintage: .year(2021))
        let achievement = StoryAchievement()
        let guestStarted = XCTestExpectation(description: "Guest request started")
        let guestFinished = XCTestExpectation(description: "Guest request returned")
        let memberFinished = XCTestExpectation(description: "Confirmed owner received the same read")
        let guestAward = AchievementBadge(number: 2, name: "物語のはじまり", requirement: "", tier: .standard, earned: true)
        let memberAward = AchievementBadge(number: 16, name: "物語をたどって", requirement: "", tier: .standard, earned: true)
        var guestResponse: CheckedContinuation<Void, Never>?
        var memberRequests: [StoryReadRequest] = []

        let submit: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge] = { request in
            if request.ownerID == guestID {
                await withCheckedContinuation { continuation in
                    guestResponse = continuation
                    guestStarted.fulfill()
                }
                guestFinished.fulfill()
                return [guestAward]
            }
            XCTAssertEqual(request.ownerID, memberID)
            XCTAssertEqual(request.storyID, editionID)
            XCTAssertEqual(request.vintage, .year(2021))
            memberRequests.append(request)
            memberFinished.fulfill()
            return [memberAward]
        }

        achievement.reassignAfterSave(ownerID: memberID, storyID: editionID, using: submit)
        achievement.complete(guestRead, using: submit)
        await fulfillment(of: [guestStarted], timeout: 2)
        achievement.reassignAfterSave(ownerID: guestID, storyID: editionID, using: submit)
        achievement.reassignAfterSave(ownerID: memberID, storyID: UUID(), using: submit)
        XCTAssertTrue(memberRequests.isEmpty)

        achievement.reassignAfterSave(ownerID: memberID, storyID: editionID, using: submit)
        await fulfillment(of: [memberFinished], timeout: 2)
        XCTAssertEqual(achievement.badges, [memberAward])
        guestResponse?.resume()
        await fulfillment(of: [guestFinished], timeout: 2)
        XCTAssertEqual(achievement.badges, [memberAward])
        XCTAssertEqual(memberRequests.count, 1)
    }

    func testAccountProfileRequestsUseTheExpectedOwnerAndAnExactHeadCount() async throws {
        let owner = AuthOwner(id: UUID(), isAnonymous: false)
        let configuration = try XCTUnwrap(SupabaseAuthConfiguration(
            url: "https://example.com", publishableKey: "sb_publishable_example"
        ))
        let refreshedSession = expectation(description: "Profile write synchronizes the session")
        refreshedSession.expectedFulfillmentCount = 2
        let profile = AccountProfileClient(
            configuration: configuration,
            accessToken: { expected in
                XCTAssertEqual(expected, owner)
                return "owner-token"
            },
            isCurrentOwner: { $0 == owner },
            refreshSession: { currentOwner, name in
                XCTAssertEqual(currentOwner, owner)
                XCTAssertTrue(name.value == "花" || name.value == nil)
                refreshedSession.fulfill()
            },
            fetch: { request in
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer owner-token")
                let url = try XCTUnwrap(request.url)
                if url.path == "/rest/v1/wine_records" {
                    XCTAssertEqual(request.httpMethod, "HEAD")
                    XCTAssertEqual(request.value(forHTTPHeaderField: "Prefer"), "count=exact")
                    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    XCTAssertEqual(
                        query?.first { $0.name == "user_id" }?.value?.lowercased(),
                        "eq.\(owner.id.uuidString.lowercased())"
                    )
                    let response = try XCTUnwrap(HTTPURLResponse(
                        url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Range": "*/12"]
                    ))
                    return (Data(), response)
                }
                XCTAssertEqual(url.path, "/auth/v1/user")
                var metadata = ["display_name": "美咲", "full_name": "Apple Name"]
                if request.httpMethod == "PUT" {
                    let body = try XCTUnwrap(request.httpBody)
                    let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                    let data = try XCTUnwrap(payload["data"] as? [String: Any])
                    XCTAssertEqual(Set(data.keys), ["display_name"])
                    if let name = data["display_name"] as? String {
                        XCTAssertEqual(name, "花")
                        metadata["display_name"] = name
                    } else {
                        XCTAssertTrue(data["display_name"] is NSNull)
                        metadata.removeValue(forKey: "display_name")
                    }
                } else {
                    XCTAssertEqual(request.httpMethod, "GET")
                }
                let data = try JSONSerialization.data(withJSONObject: [
                    "id": owner.id.uuidString, "is_anonymous": false, "user_metadata": metadata
                ])
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: nil, headerFields: nil
                ))
                return (data, response)
            }
        )

        let loaded = try await profile.load(owner)
        XCTAssertEqual(loaded, AccountProfile(displayName: "美咲", recordCount: 12))
        try await profile.saveDisplayName(owner, try XCTUnwrap(AccountDisplayName("花")))
        let empty = try XCTUnwrap(AccountDisplayName("　 "))
        try await profile.saveDisplayName(owner, empty)
        await fulfillment(of: [refreshedSession], timeout: 1)
    }

    func testAccountProfileDoesNotPublishDataAfterAnAccountSwitchOrWriteAsGuest() async throws {
        let previous = AuthOwner(id: UUID(), isAnonymous: false)
        let current = AuthOwner(id: UUID(), isAnonymous: false)
        let guest = AuthOwner(id: current.id, isAnonymous: true)
        let configuration = try XCTUnwrap(SupabaseAuthConfiguration(
            url: "https://example.com", publishableKey: "sb_publishable_example"
        ))
        let profile = AccountProfileClient(
            configuration: configuration,
            accessToken: { owner in
                XCTAssertEqual(owner, previous)
                return "previous-owner-token"
            },
            isCurrentOwner: { $0 == current },
            refreshSession: { _, _ in XCTFail("Cannot refresh a different owner's session.") },
            fetch: { request in
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer previous-owner-token")
                let countsRecords = url.path == "/rest/v1/wine_records"
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: nil,
                    headerFields: countsRecords ? ["Content-Range": "*/0"] : nil
                ))
                if countsRecords {
                    XCTAssertEqual(request.httpMethod, "HEAD")
                    return (Data(), response)
                }
                XCTAssertEqual(url.path, "/auth/v1/user")
                let data = try JSONSerialization.data(withJSONObject: [
                    "id": previous.id.uuidString, "is_anonymous": false, "user_metadata": ["display_name": "美咲"]
                ])
                return (data, response)
            }
        )

        do {
            _ = try await profile.load(previous)
            XCTFail("An earlier member's profile should be discarded after switching accounts.")
        } catch AuthenticationFailure.ownerChanged {
        }

        let name = try XCTUnwrap(AccountDisplayName("美咲"))
        do {
            try await profile.saveDisplayName(previous, name)
            XCTFail("A stale profile update cannot refresh the new owner's session.")
        } catch AuthenticationFailure.ownerChanged {
        }

        do {
            _ = try await profile.load(guest)
            XCTFail("Guests should not request profile metadata or counts.")
        } catch AuthenticationFailure.ownerChanged {
        }

        do {
            try await profile.saveDisplayName(guest, name)
            XCTFail("Guests should not update profile metadata.")
        } catch AuthenticationFailure.ownerChanged {
        }
    }

    func testAccountProfileUpdateExcludesSignOutUntilTheSessionIsSynchronized() async throws {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: member)
        let authentication = AuthenticationSession(backend: backend)

        try await authentication.updateMemberProfile(for: member) {
            do {
                try await authentication.signOut(expectedOwnerID: member.id)
                XCTFail("Sign-out cannot replace the session during a profile update.")
            } catch AuthenticationFailure.operationInProgress {
            }
        }

        try await authentication.signOut(expectedOwnerID: member.id)
        let signOuts = await backend.signOuts
        XCTAssertEqual(signOuts, 1)
    }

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
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        var savedDrafts: [RecordSaveDraft] = []

        await gate.requestSave(draft: draft) { savedDrafts.append($0.draft) }
        let first = try XCTUnwrap(gate.prompt)
        gate.cancelPrompt(first)

        await gate.requestSave(draft: draft) { savedDrafts.append($0.draft) }
        let retry = try XCTUnwrap(gate.prompt)
        XCTAssertNotEqual(retry, first)

        await gate.authorize(first, with: .test)
        XCTAssertEqual(gate.prompt, retry)
        XCTAssertTrue(savedDrafts.isEmpty)
        let owner = try await authentication.ownerForSave(guest.id)
        let links = await backend.links
        XCTAssertEqual(owner, guest)
        XCTAssertEqual(links, 0)
    }

    @MainActor
    func testGuestLinkKeepsOwnerAndSavesOnce() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: guest.id, isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        var saved: [RecordSaveAuthorization] = []

        await gate.requestSave(draft: draft) { saved.append($0) }
        let prompt = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(prompt.step, .linkApple)
        await backend.setLinkedOwner(member)
        async let first: Void = gate.authorize(prompt, with: .test)
        async let second: Void = gate.authorize(prompt, with: .test)
        _ = await (first, second)

        XCTAssertNil(gate.prompt)
        XCTAssertNil(gate.failure)
        XCTAssertEqual(saved.map(\.draft), [draft])
        XCTAssertEqual(saved.map(\.ownerID), [guest.id])
        let links = await backend.links
        XCTAssertEqual(links, 1)
    }

    @MainActor
    func testDifferentOwnerCannotSaveTheGuestDraft() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let stranger = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        await backend.setLinkedOwner(stranger)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        var saved = false

        await gate.requestSave(draft: RecordSaveDraft(id: UUID(), ownerID: guest.id)) { _ in saved = true }
        let prompt = try XCTUnwrap(gate.prompt)
        await gate.authorize(prompt, with: .test)

        XCTAssertFalse(saved)
        XCTAssertEqual(gate.failure, .ownerChanged)
        XCTAssertEqual(gate.prompt, prompt)
    }

    @MainActor
    func testSwitchRequiresConfirmationAndTheSameAppleAccount() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        var saved: [RecordSaveAuthorization] = []

        await backend.failNextLink()
        await backend.setLinkedOwner(member)
        await gate.requestSave(draft: draft) { saved.append($0) }
        let link = try XCTUnwrap(gate.prompt)
        await gate.authorize(link, with: .test)

        let confirmation = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(confirmation.step, .confirmExistingAccount)
        await gate.authorize(confirmation, with: .freshTest)
        let stillGuest = try await authentication.currentOwner()
        let signInsWithoutConfirmation = await backend.appleSignIns
        XCTAssertEqual(stillGuest, guest)
        XCTAssertEqual(signInsWithoutConfirmation, 0)

        gate.confirmExistingAccount(confirmation)
        let signIn = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(signIn.step, .signInExistingAccount)
        await gate.authorize(link, with: .freshTest)
        await gate.authorize(signIn, with: .otherAppleAccount)
        XCTAssertEqual(gate.failure, .appleAccountChanged)
        let signInsWithDifferentAppleAccount = await backend.appleSignIns
        XCTAssertEqual(signInsWithDifferentAppleAccount, 0)
        XCTAssertTrue(saved.isEmpty)

        async let first: Void = gate.authorize(signIn, with: .freshTest)
        async let second: Void = gate.authorize(signIn, with: .freshTest)
        _ = await (first, second)

        XCTAssertEqual(saved.map(\.draft), [draft])
        XCTAssertEqual(saved.map(\.ownerID), [member.id])
        XCTAssertNil(gate.failure)
        XCTAssertNil(gate.prompt)
        let switches = await backend.appleSignIns
        let signOuts = await backend.signOuts
        XCTAssertEqual(switches, 1)
        XCTAssertEqual(signOuts, 0)
    }

    @MainActor
    func testCancelledConfirmedSwitchKeepsGuestAndIgnoresLateResults() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        let signIn = try await confirmSwitch(draft, gate: gate, backend: backend) { _ in
            XCTFail("Cancelled authorization must preserve the draft.")
        }

        gate.cancelPrompt(signIn)
        await gate.authorize(signIn, with: .freshTest)

        let owner = try await authentication.currentOwner()
        let attempts = await backend.appleSignIns
        XCTAssertEqual(owner, guest)
        XCTAssertNil(gate.prompt)
        XCTAssertEqual(attempts, 0)
    }

    @MainActor
    func testFailedSwitchKeepsGuestUntilSuccessfulSignIn() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let authentication = AuthenticationSession(backend: backend)
        let gate = RecordSaveGate(authentication: authentication)
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        var saved: [RecordSaveAuthorization] = []
        let signIn = try await confirmSwitch(draft, gate: gate, backend: backend) { saved.append($0) }

        await gate.authorize(signIn, with: .freshTest)
        let owner = try await authentication.currentOwner()
        XCTAssertEqual(owner, guest)
        XCTAssertEqual(gate.prompt, signIn)
        XCTAssertEqual(gate.failure, .appleAuthorizationFailed)
        XCTAssertTrue(saved.isEmpty)

        await backend.setLinkedOwner(member)
        let retry = AppleIdentity(token: "retry", nonce: "retry", appleUserID: .testAppleUserID)
        await gate.authorize(signIn, with: retry)

        XCTAssertEqual(saved.map(\.draft), [draft])
        XCTAssertEqual(saved.map(\.ownerID), [member.id])
        XCTAssertNil(gate.failure)
    }

    @MainActor
    func testSwitchedDraftRetriesSavingForTheSameActiveAccount() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        await backend.setLinkedOwner(member)
        let signIn = try await confirmSwitch(draft, gate: gate, backend: backend) { authorization in
            XCTAssertEqual(authorization.ownerID, member.id)
            throw TestAuthenticationBackend.Failure.network
        }
        await gate.authorize(signIn, with: .freshTest)
        XCTAssertEqual(gate.failure, .saveFailed)

        var saved: [RecordSaveAuthorization] = []
        await gate.requestSave(draft: draft) { saved.append($0) }

        XCTAssertEqual(saved.map(\.draft), [draft])
        XCTAssertEqual(saved.map(\.ownerID), [member.id])
        XCTAssertNil(gate.prompt)
        XCTAssertNil(gate.failure)
        let signIns = await backend.appleSignIns
        XCTAssertEqual(signIns, 1)
    }

    @MainActor
    func testSwitchAuthorizationCannotBeReusedForAnotherDraftOrAccount() async throws {
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: guest)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        let draft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        await backend.setLinkedOwner(member)
        let signIn = try await confirmSwitch(draft, gate: gate, backend: backend) { _ in
            throw TestAuthenticationBackend.Failure.network
        }
        await gate.authorize(signIn, with: .freshTest)

        await backend.setCurrent(AuthOwner(id: UUID(), isAnonymous: false))
        await gate.requestSave(draft: draft) { _ in XCTFail("The new account did not authorize this draft.") }
        XCTAssertEqual(gate.failure, .ownerChanged)

        await backend.setCurrent(member)
        let otherDraft = RecordSaveDraft(id: UUID(), ownerID: guest.id)
        await gate.requestSave(draft: otherDraft) { _ in XCTFail("The original consent covered one draft.") }
        XCTAssertEqual(gate.failure, .ownerChanged)
    }

    @MainActor
    private func confirmSwitch(
        _ draft: RecordSaveDraft,
        gate: RecordSaveGate,
        backend: TestAuthenticationBackend,
        save: @escaping @MainActor (RecordSaveAuthorization) async throws -> Void
    ) async throws -> RecordSaveGate.Prompt {
        await backend.failNextLink()
        await gate.requestSave(draft: draft, perform: save)
        let link = try XCTUnwrap(gate.prompt)
        await gate.authorize(link, with: .test)
        let confirmation = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(confirmation.step, .confirmExistingAccount)
        gate.confirmExistingAccount(confirmation)
        let signIn = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(signIn.step, .signInExistingAccount)
        return signIn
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

    func testLocalLogoutCanRequireThePresentedMember() async throws {
        let member = AuthOwner(id: UUID(), isAnonymous: false)
        let backend = TestAuthenticationBackend(current: member)
        let authentication = AuthenticationSession(backend: backend)

        do {
            try await authentication.signOut(expectedOwnerID: UUID())
            XCTFail("A stale logout confirmation must preserve the current member.")
        } catch let failure as AuthenticationFailure {
            XCTAssertEqual(failure, .ownerChanged)
        }
        let original = try await authentication.currentOwner()
        XCTAssertEqual(original, member)

        try await authentication.signOut(expectedOwnerID: member.id)
        let signedOut = try await authentication.currentOwner()
        XCTAssertNil(signedOut)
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

        let draft = RecordSaveDraft(id: UUID(), ownerID: member.id)
        await gate.requestSave(draft: draft) { savedOwners.append($0.ownerID) }

        XCTAssertNil(gate.prompt)
        XCTAssertEqual(savedOwners, [member.id])
        let links = await backend.links
        XCTAssertEqual(links, 0)
    }
}

private extension AppleIdentity {
    static let test = Self(token: "fixture", nonce: "fixture", appleUserID: .testAppleUserID)
    static let freshTest = Self(token: "fresh", nonce: "fresh", appleUserID: .testAppleUserID)
    static let otherAppleAccount = Self(token: "other", nonce: "other", appleUserID: "other-apple-user")
}

private extension String {
    static let testAppleUserID = "apple-user"
}

actor TestAuthenticationBackend: AuthenticationBackend {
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
    private(set) var signOuts = 0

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

    func signOut(expectedOwnerID: UUID?) async throws {
        if let expectedOwnerID, current?.id != expectedOwnerID {
            throw AuthenticationFailure.ownerChanged
        }
        signOuts += 1
        current = nil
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

    func setCurrent(_ owner: AuthOwner) {
        current = owner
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
