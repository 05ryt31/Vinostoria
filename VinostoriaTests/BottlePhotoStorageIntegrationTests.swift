import Supabase
import UIKit
import XCTest
@testable import Vinostoria

final class BottlePhotoStorageIntegrationTests: XCTestCase {
    private actor CatalogPhotoFixture {
        private(set) var requests = 0
        private var status: String?

        init(status: String? = nil) {
            self.status = status
        }

        func setStatus(_ status: String?) {
            self.status = status
        }

        func fetch() throws -> Data {
            requests += 1
            if let status { throw StorageError(statusCode: status, message: "Fixture") }
            return Data([1])
        }
    }

    @MainActor
    func testCatalogPhotoCacheReusesBytesForTheSameCuvee() async throws {
        let cache = CatalogBottlePhotoCache()
        let source = CatalogPhotoFixture()
        let cuveeID = UUID()
        let ownerID = UUID()

        async let first = cache.load(cuveeID: cuveeID, ownerID: ownerID) { try await source.fetch() }
        async let second = cache.load(cuveeID: cuveeID, ownerID: ownerID) { try await source.fetch() }
        let (firstBytes, secondBytes) = try await (first, second)
        let repeated = try await cache.load(cuveeID: cuveeID, ownerID: ownerID) { try await source.fetch() }

        XCTAssertEqual(firstBytes, Data([1]))
        XCTAssertEqual(secondBytes, firstBytes)
        XCTAssertEqual(repeated, firstBytes)
        let count = await source.requests
        XCTAssertEqual(count, 1)
    }

    @MainActor
    func testCatalogPhotoCacheRetriesAMissingImageAfterFiveMinutes() async throws {
        let cache = CatalogBottlePhotoCache()
        let source = CatalogPhotoFixture(status: "404")
        let cuveeID = UUID()
        let ownerID = UUID()
        let now = Date(timeIntervalSince1970: 1_000)

        for time in [now, now.addingTimeInterval(299)] {
            do {
                _ = try await cache.load(cuveeID: cuveeID, ownerID: ownerID, now: time) { try await source.fetch() }
                XCTFail("The missing object should allow the card to fall back to its captured photo.")
            } catch let error as StorageError {
                XCTAssertEqual(error.statusCode, "404")
            }
        }
        let countBeforeExpiry = await source.requests
        XCTAssertEqual(countBeforeExpiry, 1)

        await source.setStatus(nil)
        let published = try await cache.load(cuveeID: cuveeID, ownerID: ownerID, now: now.addingTimeInterval(300)) {
            try await source.fetch()
        }
        XCTAssertEqual(published, Data([1]))
        let countAfterExpiry = await source.requests
        XCTAssertEqual(countAfterExpiry, 2)
    }

    @MainActor
    func testCatalogPhotoCacheDoesNotCacheAuthorizationOrServerFailures() async throws {
        let cache = CatalogBottlePhotoCache()
        let source = CatalogPhotoFixture(status: "403")
        let cuveeID = UUID()
        let ownerID = UUID()

        for status in ["403", "503"] {
            await source.setStatus(status)
            do {
                _ = try await cache.load(cuveeID: cuveeID, ownerID: ownerID) { try await source.fetch() }
                XCTFail("The request should fail.")
            } catch let error as StorageError {
                XCTAssertEqual(error.statusCode, status)
            }
        }

        await source.setStatus(nil)
        let bytes = try await cache.load(cuveeID: cuveeID, ownerID: ownerID) { try await source.fetch() }
        XCTAssertEqual(bytes, Data([1]))
        let count = await source.requests
        XCTAssertEqual(count, 3)
    }

    @MainActor
    func testCatalogCoverWinsAndAnUnreadableCoverFallsBackToTheRecordedPhoto() async throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 3, height: 6))
        let valid = renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3, height: 6))
        }
        let cuveeID = UUID()
        let catalog = await SavedBottleRecordRow.loadThumbnail(
            cuveeID: cuveeID, longestSide: 12,
            loadCatalog: { id in id == cuveeID ? valid : Data() },
            loadCaptured: { Data() }
        )
        XCTAssertEqual(catalog?.isCatalog, true)

        let fallback = await SavedBottleRecordRow.loadThumbnail(
            cuveeID: cuveeID, longestSide: 12,
            loadCatalog: { _ in Data() }, loadCaptured: { valid }
        )
        XCTAssertEqual(fallback?.isCatalog, false)

        let manual = await SavedBottleRecordRow.loadThumbnail(
            cuveeID: nil, longestSide: 12,
            loadCatalog: { _ in valid }, loadCaptured: { Data() }
        )
        XCTAssertNil(manual)
    }

    @MainActor
    func testPrivatePhotoCanBeSavedAndReadThroughItsWineRecord() async throws {
        let fixture = try await authenticatedFixtures()
        let photo = try await makePhoto(ownerID: fixture.owner.id)
        let repository = BottlePhotoStorage(client: fixture.ownerClient)
        let backend = TestAuthenticationBackend(current: fixture.owner)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        var uploadedPath: String?

        await gate.requestSave(draft: photo.saveDraft) { authorization in
            uploadedPath = try await repository.upload(photo, authorization: authorization)
        }

        XCTAssertNil(gate.failure)
        let path = try XCTUnwrap(uploadedPath)
        XCTAssertEqual(path, BottlePhotoStorage.path(ownerID: fixture.owner.id, recordID: photo.id))

        let inserted = FixtureRecord(id: photo.id, photoPath: path)
        try await fixture.ownerClient.from("wine_records").insert(inserted).execute()
        let record: SavedPhoto = try await fixture.ownerClient.from("wine_records")
            .select("photo_path").eq("id", value: photo.id.uuidString).single().execute().value
        let downloaded = try await repository.download(path: record.photoPath)
        XCTAssertEqual(downloaded, photo.jpegData)
        XCTAssertNotNil(UIImage(data: downloaded))

        do {
            _ = try await fixture.readerClient.storage.from("bottle-photos").download(path: record.photoPath)
            XCTFail("The private bucket returned the photo to a different user.")
        } catch is StorageError {
        }
    }

    @MainActor
    func testConfirmedSwitchSavesOnlyTheOriginalGuestPhotoUnderTheNewOwner() async throws {
        let fixture = try await authenticatedFixtures()
        let guest = AuthOwner(id: UUID(), isAnonymous: true)
        let photo = try await makePhoto(ownerID: guest.id)
        let repository = BottlePhotoStorage(client: fixture.ownerClient)
        let backend = TestAuthenticationBackend(current: guest)
        let gate = RecordSaveGate(authentication: AuthenticationSession(backend: backend))
        await backend.failNextLink()
        await backend.setLinkedOwner(fixture.owner)

        var saved: (authorization: RecordSaveAuthorization, path: String)?
        await gate.requestSave(draft: photo.saveDraft) { authorization in
            let path = try await repository.upload(photo, authorization: authorization)
            let record = FixtureRecord(id: authorization.draft.id, photoPath: path)
            try await fixture.ownerClient.from("wine_records").insert(record).execute()
            saved = (authorization, path)
        }
        let link = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(link.step, .linkApple)
        await gate.authorize(link, with: AppleIdentity(token: "link", nonce: "link", appleUserID: "existing-account"))
        let confirmation = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(confirmation.step, .confirmExistingAccount)
        XCTAssertNil(saved)

        gate.confirmExistingAccount(confirmation)
        let signIn = try XCTUnwrap(gate.prompt)
        XCTAssertEqual(signIn.step, .signInExistingAccount)
        await gate.authorize(signIn, with: AppleIdentity(token: "sign-in", nonce: "sign-in", appleUserID: "existing-account"))

        XCTAssertNil(gate.failure)
        let (authorization, path) = try XCTUnwrap(saved)
        XCTAssertEqual(path, BottlePhotoStorage.path(ownerID: fixture.owner.id, recordID: photo.id))
        let retriedPath = try await repository.upload(photo, authorization: authorization)
        XCTAssertEqual(retriedPath, path)
        let record: SavedPhoto = try await fixture.ownerClient.from("wine_records").select("photo_path")
            .eq("id", value: photo.id.uuidString).eq("user_id", value: fixture.owner.id.uuidString).single().execute().value
        XCTAssertEqual(record.photoPath, path)
        let downloaded = try await repository.download(path: record.photoPath)
        XCTAssertEqual(downloaded, photo.jpegData)

        let otherPhoto = try await makePhoto(ownerID: guest.id)
        do {
            _ = try await repository.upload(otherPhoto, authorization: authorization)
            XCTFail("The approval covered only the original photo draft.")
        } catch let error as BottlePhotoStorage.AccessError {
            XCTAssertEqual(error, .draftMismatch)
        }

        let readerRepository = BottlePhotoStorage(client: fixture.readerClient)
        do {
            _ = try await readerRepository.upload(photo, authorization: authorization)
            XCTFail("The approval cannot be reused from a different session.")
        } catch let error as BottlePhotoStorage.AccessError {
            XCTAssertEqual(error, .ownerMismatch)
        }

        let misattributedDraft = RecordSaveDraft(id: photo.id, ownerID: fixture.owner.id)
        var wrongAuthorization: RecordSaveAuthorization?
        await gate.requestSave(draft: misattributedDraft) { wrongAuthorization = $0 }
        let issuedForOtherSource = try XCTUnwrap(wrongAuthorization)
        do {
            _ = try await repository.upload(photo, authorization: issuedForOtherSource)
            XCTFail("A matching draft ID cannot approve a different original owner.")
        } catch let error as BottlePhotoStorage.AccessError {
            XCTAssertEqual(error, .draftMismatch)
        }
    }

    @MainActor
    private func authenticatedFixtures() async throws -> FixtureClients {
        let settings = ProcessInfo.processInfo.environment
        guard let rawURL = settings["VINOSTORIA_STORAGE_TEST_URL"],
              let url = URL(string: rawURL), url.scheme == "http", url.host == "127.0.0.1",
              let key = settings["VINOSTORIA_STORAGE_TEST_KEY"], key.hasPrefix("sb_publishable_"),
              let email = settings["VINOSTORIA_STORAGE_TEST_EMAIL"],
              let password = settings["VINOSTORIA_STORAGE_TEST_PASSWORD"],
              let readerEmail = settings["VINOSTORIA_STORAGE_TEST_READER_EMAIL"],
              let readerPassword = settings["VINOSTORIA_STORAGE_TEST_READER_PASSWORD"] else {
            throw XCTSkip("Configure an isolated local Supabase with two password-authenticated fixture users.")
        }

        let ownerKey = UUID().uuidString
        let readerKey = UUID().uuidString
        let storage = SessionKeychainStorage()
        addTeardownBlock {
            try? storage.remove(key: ownerKey)
            try? storage.remove(key: readerKey)
        }
        let ownerClient = SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(auth: .init(storage: storage, storageKey: ownerKey))
        )
        let readerClient = SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(auth: .init(storage: storage, storageKey: readerKey))
        )
        let owner = try await ownerClient.auth.signIn(email: email, password: password).user
        _ = try await readerClient.auth.signIn(email: readerEmail, password: readerPassword)
        return FixtureClients(owner: AuthOwner(id: owner.id, isAnonymous: owner.isAnonymous), ownerClient: ownerClient, readerClient: readerClient)
    }

    @MainActor
    private func makePhoto(ownerID: UUID) async throws -> ScanPhoto {
        let fixture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 88)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 88))
        }
        return try await ScanPhoto.prepare(try XCTUnwrap(fixture.pngData()), ownerID: ownerID, mode: .bottle)
    }

    private struct FixtureClients {
        let owner: AuthOwner
        let ownerClient: SupabaseClient
        let readerClient: SupabaseClient
    }

    private struct FixtureRecord: Encodable {
        let id: UUID
        let photoPath: String
        let wineName = "Photo storage fixture"
        let producer = "Vinostoria test"
        let stars = 3
        let tastedOn = "2026-01-02"

        enum CodingKeys: String, CodingKey {
            case id, stars
            case photoPath = "photo_path"
            case wineName = "manual_wine_name"
            case producer = "manual_producer_name"
            case tastedOn = "tasted_on"
        }
    }

    private struct SavedPhoto: Decodable {
        let photoPath: String

        enum CodingKeys: String, CodingKey {
            case photoPath = "photo_path"
        }
    }
}

#if DEBUG
final class CatalogPreviewSeedTests: XCTestCase {
    private let item = """
    {"id":"f8c356e6-6d1d-4da4-a074-de67a1f8f458","name":"ブルゴーニュ","nameOriginal":"Bourgogne","producer":"ルイ・ジャド","producerOriginal":"Louis Jadot","country":"フランス","region":"ブルゴーニュ","grapes":["ピノ・ノワール"],"style":"赤","vintages":["2023"],"hasImage":true}
    """

    func testSeedIsSearchableByJapaneseAndOriginalText() throws {
        let seed = try CatalogPreviewSeed(data: Data("[\(item)]".utf8))
        XCTAssertEqual(seed.entries.count, 1)
        XCTAssertEqual(seed.imageCount, 1)
        XCTAssertEqual(seed.entries(matching: "  louis  ").count, 1)
        XCTAssertEqual(seed.entries(matching: "ピノ・ノワール").count, 1)
        XCTAssertEqual(seed.entries(matching: "山梨").count, 0)
    }

    func testSeedRejectsDuplicateOrEmptyCatalogs() throws {
        XCTAssertThrowsError(try CatalogPreviewSeed(data: Data("[\(item),\(item)]".utf8)))
        XCTAssertThrowsError(try CatalogPreviewSeed(data: Data("[]".utf8)))
    }
}
#endif
