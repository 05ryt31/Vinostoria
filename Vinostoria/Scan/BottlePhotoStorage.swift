import Foundation
import Supabase

struct BottlePhotoStorage: Sendable {
    enum AccessError: Error, Equatable {
        case draftMismatch
        case invalidPath
        case ownerMismatch
        case requiresSignIn
    }

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func upload(_ photo: ScanPhoto, authorization: RecordSaveAuthorization) async throws -> String {
        guard authorization.draft == photo.saveDraft else { throw AccessError.draftMismatch }
        let owner = try await client.auth.session.user
        guard owner.id == authorization.ownerID else { throw AccessError.ownerMismatch }
        guard !owner.isAnonymous else { throw AccessError.requiresSignIn }

        let path = Self.path(ownerID: authorization.ownerID, recordID: authorization.draft.id)
        let bucket = client.storage.from("bottle-photos")
        let options = FileOptions(cacheControl: "0", contentType: "image/jpeg", upsert: false)
        do {
            try await bucket.upload(path, data: photo.jpegData, options: options)
        } catch {
            try Task.checkCancellation()
            guard Self.canVerifyExistingObject(after: error),
                  let existingData = try? await bucket.download(path: path),
                  existingData == photo.jpegData else { throw error }
        }
        return path
    }

    func download(path: String) async throws -> Data {
        guard let ownerID = Self.ownerID(for: path) else { throw AccessError.invalidPath }
        let owner = try await client.auth.session.user
        guard owner.id == ownerID else { throw AccessError.ownerMismatch }
        return try await client.storage.from("bottle-photos").download(path: path)
    }

    static func path(ownerID: UUID, recordID: UUID) -> String {
        "\(ownerID.uuidString.lowercased())/\(recordID.uuidString.lowercased()).jpg"
    }

    static func ownerID(for path: String) -> UUID? {
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 2,
              let ownerID = UUID(uuidString: String(segments[0])),
              segments[0] == ownerID.uuidString.lowercased(),
              segments[1].wholeMatch(of: /[A-Za-z0-9_-][A-Za-z0-9._-]*/) != nil else { return nil }
        return ownerID
    }

    private static func canVerifyExistingObject(after error: any Error) -> Bool {
        if let storage = error as? StorageError {
            return storage.statusCode == "409" || storage.error == "Duplicate" ||
                (storage.statusCode.flatMap(Int.init) ?? 0) >= 500
        }
        if let transport = error as? URLError { return transport.code != .cancelled }
        return error is DecodingError
    }
}
