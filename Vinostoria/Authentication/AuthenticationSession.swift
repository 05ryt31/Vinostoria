import Foundation

struct AuthOwner: Hashable, Identifiable, Sendable {
    let id: UUID
    let isAnonymous: Bool
}

struct AppleIdentity: Sendable {
    let token: String
    let nonce: String
    let appleUserID: String
    /// Single-use code for revoking Sign in with Apple when the account is deleted.
    var authorizationCode: String? = nil
}

enum AuthenticationFailure: Error, Equatable {
    case configurationUnavailable
    case serviceUnavailable
    case ownerUnavailable
    case ownerChanged
    case ownerAlreadyActive
    case identityAlreadyLinked
    case appleAccountChanged
    case operationInProgress
    case appleAuthorizationFailed
    case saveFailed

    var message: String {
        switch self {
        case .configurationUnavailable:
            "認証の設定を確認してください。"
        case .serviceUnavailable:
            "接続を確認して、もう一度お試しください。"
        case .ownerUnavailable:
            "この記録の認証情報を確認できませんでした。"
        case .ownerChanged:
            "この記録を始めたときのアカウントで続けてください。"
        case .ownerAlreadyActive:
            "今の利用状況はマイページで確認できます。"
        case .identityAlreadyLinked:
            "このAppleアカウントは、すでにVinostoriaに登録されています。"
        case .appleAccountChanged:
            "最初に選んだAppleアカウントで続けてください。"
        case .operationInProgress:
            "認証を処理しています。少し待ってからお試しください。"
        case .appleAuthorizationFailed:
            "Appleでサインインできませんでした。もう一度お試しください。"
        case .saveFailed:
            "記録を保存できませんでした。もう一度お試しください。"
        }
    }
}

protocol AuthenticationBackend: Sendable {
    func currentOwner() async throws -> AuthOwner?
    func signInGuest() async throws -> AuthOwner
    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner
    func linkApple(_ identity: AppleIdentity, to ownerID: UUID) async throws -> AuthOwner
    func signOut(expectedOwnerID: UUID?) async throws
}

actor AuthenticationSession {
    private enum Operation {
        case openScan
        case signInApple
        case linkApple
        case switchAccount
        case signOut
        case updateProfile
        case deleteAccount
    }

    private struct InFlight {
        let id: UUID
        let operation: Operation
        let result: Task<AuthOwner?, Error>
    }

    private let backend: any AuthenticationBackend
    private var inFlight: InFlight?

    init(backend: any AuthenticationBackend) {
        self.backend = backend
    }

    func currentOwner() async throws -> AuthOwner? {
        if let inFlight {
            _ = await inFlight.result.result
        }
        return try await backend.currentOwner()
    }

    func signInApple(_ identity: AppleIdentity) async throws -> AuthOwner {
        guard inFlight == nil else { throw AuthenticationFailure.operationInProgress }

        return try await runForOwner(.signInApple) { [backend] in
            guard try await backend.currentOwner() == nil else {
                throw AuthenticationFailure.ownerAlreadyActive
            }
            let member = try await backend.signInApple(identity)
            guard !member.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
            return member
        }
    }

    func ownerForScan() async throws -> AuthOwner {
        if let inFlight {
            guard let owner = try await inFlight.result.value else {
                throw AuthenticationFailure.ownerUnavailable
            }
            return owner
        }

        return try await runForOwner(.openScan) { [backend] in
            if let existing = try await backend.currentOwner() {
                return existing
            }
            return try await backend.signInGuest()
        }
    }

    func ownerForSave(_ id: UUID) async throws -> AuthOwner {
        if let inFlight {
            _ = try await inFlight.result.value
        }
        return try await Self.requireOwner(id, from: backend)
    }

    func linkApple(_ identity: AppleIdentity, to id: UUID) async throws -> AuthOwner {
        if let inFlight, inFlight.operation != .openScan {
            throw AuthenticationFailure.operationInProgress
        }

        let scan = inFlight?.result
        return try await runForOwner(.linkApple) { [backend] in
            _ = try await scan?.value
            let owner = try await Self.requireOwner(id, from: backend)
            if !owner.isAnonymous {
                return owner
            }

            let linked = try await backend.linkApple(identity, to: id)
            guard linked.id == id else { throw AuthenticationFailure.ownerChanged }
            guard !linked.isAnonymous else { throw AuthenticationFailure.appleAuthorizationFailed }
            return linked
        }
    }

    func switchFromGuest(_ identity: AppleIdentity, guestID: UUID) async throws -> AuthOwner {
        guard inFlight == nil else { throw AuthenticationFailure.operationInProgress }

        return try await runForOwner(.switchAccount) { [backend] in
            let guest = try await Self.requireOwner(guestID, from: backend)
            guard guest.isAnonymous else { throw AuthenticationFailure.ownerChanged }

            let member = try await backend.signInApple(identity)
            guard !member.isAnonymous, member.id != guestID else {
                throw AuthenticationFailure.appleAuthorizationFailed
            }
            return member
        }
    }

    func signOut(expectedOwnerID: UUID? = nil) async throws {
        guard inFlight == nil else { throw AuthenticationFailure.operationInProgress }

        _ = try await run(.signOut) { [backend] in
            try await backend.signOut(expectedOwnerID: expectedOwnerID)
            return nil
        }
    }

    func updateMemberProfile(
        for expectedOwner: AuthOwner,
        update: @escaping @Sendable () async throws -> Void
    ) async throws {
        guard !expectedOwner.isAnonymous else { throw AuthenticationFailure.ownerChanged }
        guard inFlight == nil else { throw AuthenticationFailure.operationInProgress }

        _ = try await runForOwner(.updateProfile) { [backend] in
            let owner = try await Self.requireOwner(expectedOwner.id, from: backend)
            guard owner == expectedOwner else { throw AuthenticationFailure.ownerChanged }
            try await update()
            return owner
        }
    }

    /// Deletes the account on the server, then clears this device's session (concept.md §5.1, Issue #55).
    func deleteAccount(
        _ expectedOwner: AuthOwner,
        delete: @escaping @Sendable () async throws -> AppleRevocationOutcome
    ) async throws -> AppleRevocationOutcome {
        guard inFlight == nil else { throw AuthenticationFailure.operationInProgress }

        let deletion = Task { [backend] () throws -> AppleRevocationOutcome in
            let owner = try await Self.requireOwner(expectedOwner.id, from: backend)
            guard owner == expectedOwner else { throw AuthenticationFailure.ownerChanged }
            let outcome = try await delete()
            // The server account is gone; a stale local session is also cleared on the next lookup.
            try? await backend.signOut(expectedOwnerID: expectedOwner.id)
            return outcome
        }
        let id = UUID()
        inFlight = InFlight(id: id, operation: .deleteAccount, result: Task {
            _ = try await deletion.value
            return nil
        })
        defer {
            if inFlight?.id == id {
                inFlight = nil
            }
        }
        return try await deletion.value
    }

    private func runForOwner(
        _ operation: Operation,
        work: @escaping @Sendable () async throws -> AuthOwner
    ) async throws -> AuthOwner {
        guard let owner = try await run(operation, work: { try await work() }) else {
            throw AuthenticationFailure.ownerUnavailable
        }
        return owner
    }

    private func run(
        _ operation: Operation,
        work: @escaping @Sendable () async throws -> AuthOwner?
    ) async throws -> AuthOwner? {
        let id = UUID()
        let result = Task { try await work() }
        inFlight = InFlight(id: id, operation: operation, result: result)
        defer {
            if inFlight?.id == id {
                inFlight = nil
            }
        }
        return try await result.value
    }

    private static func requireOwner(_ id: UUID, from backend: any AuthenticationBackend) async throws -> AuthOwner {
        guard let owner = try await backend.currentOwner() else {
            throw AuthenticationFailure.ownerUnavailable
        }
        guard owner.id == id else { throw AuthenticationFailure.ownerChanged }
        return owner
    }
}
