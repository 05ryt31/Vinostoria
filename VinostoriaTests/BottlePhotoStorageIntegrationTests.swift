import Supabase
import UIKit
import XCTest
@testable import Vinostoria

final class BottlePhotoStorageIntegrationTests: XCTestCase {
    @MainActor
    func testPrivatePhotoCanBeSavedAndReadThroughItsWineRecord() async throws {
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
        defer {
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
        let fixture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 88)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 88))
        }
        let photo = try await ScanPhoto.prepare(try XCTUnwrap(fixture.pngData()), ownerID: owner.id, mode: .bottle)
        let repository = BottlePhotoStorage(client: ownerClient)
        let path = try await repository.upload(photo, recordID: photo.id)
        let retriedPath = try await repository.upload(photo, recordID: photo.id)
        XCTAssertEqual(retriedPath, path)

        let inserted = FixtureRecord(id: photo.id, photoPath: path)
        try await ownerClient.from("wine_records").insert(inserted).execute()
        let record: SavedPhoto = try await ownerClient.from("wine_records")
            .select("photo_path").eq("id", value: photo.id.uuidString).single().execute().value
        let downloaded = try await repository.download(path: record.photoPath)
        XCTAssertEqual(downloaded, photo.jpegData)
        XCTAssertNotNil(UIImage(data: downloaded))

        do {
            _ = try await readerClient.storage.from("bottle-photos").download(path: record.photoPath)
            XCTFail("The private bucket returned the photo to a different user.")
        } catch is StorageError {
        }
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
