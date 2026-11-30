import Foundation
import Supabase

struct WineRecordWriter: Sendable {
    enum Failure: Error, Equatable {
        case draftMismatch
        case invalidIdentity
        case unexpectedReceipt
    }

    private let uploadPhoto: @Sendable (ScanPhoto, RecordSaveAuthorization) async throws -> String
    private let connect: @Sendable (UUID) async throws -> PostgrestClient
    private let isCurrentOwner: @Sendable (UUID) async -> Bool

    init(configuration: SupabaseAuthConfiguration, authentication: SupabaseAuthenticationBackend) {
        self.init(
            uploadPhoto: { photo, authorization in
                try await authentication.uploadRecordPhoto(photo, authorization: authorization)
            },
            connect: { ownerID in
                let token = try await authentication.accessToken(for: ownerID)
                return PostgrestClient(configuration: .init(
                    url: configuration.url.appendingPathComponent("rest/v1"),
                    headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"]
                ))
            },
            isCurrentOwner: { await authentication.isCurrentOwner($0) }
        )
    }

    init(
        uploadPhoto: @escaping @Sendable (ScanPhoto, RecordSaveAuthorization) async throws -> String,
        connect: @escaping @Sendable (UUID) async throws -> PostgrestClient,
        isCurrentOwner: @escaping @Sendable (UUID) async -> Bool
    ) {
        self.uploadPhoto = uploadPhoto
        self.connect = connect
        self.isCurrentOwner = isCurrentOwner
    }

    func save(_ request: WineRecordRequest, authorization: RecordSaveAuthorization) async throws -> WineRecord {
        guard authorization.draft == request.photo.saveDraft else { throw Failure.draftMismatch }
        guard let record = WineRecord(request: request, ownerID: authorization.ownerID) else {
            throw Failure.invalidIdentity
        }

        try Task.checkCancellation()
        let client = try await connect(record.ownerID)
        try Task.checkCancellation()
        let path = try await uploadPhoto(request.photo, authorization)
        guard path == record.photoPath else { throw Failure.unexpectedReceipt }
        try Task.checkCancellation()
        guard await isCurrentOwner(record.ownerID) else { throw AuthenticationFailure.ownerChanged }

        try Task.checkCancellation()

        let inserted: [WineRecord]
        do {
            inserted = try await client.from("wine_records")
                .upsert(record, onConflict: "id", ignoreDuplicates: true)
                .select()
                .execute().value
        } catch {
            try Task.checkCancellation()
            guard let saved = try? await read(record, using: client) else {
                try Task.checkCancellation()
                throw error
            }
            return try await receipt(saved, matching: record)
        }

        if let saved = inserted.first {
            return try await receipt(saved, matching: record)
        }
        guard let saved = try await read(record, using: client) else { throw Failure.unexpectedReceipt }
        return try await receipt(saved, matching: record)
    }

    private func read(_ record: WineRecord, using client: PostgrestClient) async throws -> WineRecord? {
        let rows: [WineRecord] = try await client.from("wine_records")
            .select()
            .eq("id", value: record.id.uuidString)
            .eq("user_id", value: record.ownerID.uuidString)
            .limit(1)
            .execute().value
        return rows.first
    }

    private func receipt(_ saved: WineRecord, matching record: WineRecord) async throws -> WineRecord {
        try Task.checkCancellation()
        guard await isCurrentOwner(record.ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
        guard saved.id == record.id, saved.ownerID == record.ownerID, saved.photoPath == record.photoPath else {
            throw Failure.unexpectedReceipt
        }
        return saved
    }
}
