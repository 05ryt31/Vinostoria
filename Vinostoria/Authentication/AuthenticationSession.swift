import Foundation

struct AuthOwner: Equatable, Identifiable, Sendable {
    let id: UUID
    let isAnonymous: Bool
}

struct AppleIdentity: Sendable {
    let token: String
    let nonce: String
}

enum AuthenticationFailure: Error, Equatable {
    case configurationUnavailable
    case serviceUnavailable
    case ownerUnavailable
    case ownerChanged
    case ownerAlreadyActive
    case identityAlreadyLinked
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
            "この端末には利用中のアカウントがあります。"
        case .identityAlreadyLinked:
            "このAppleアカウントは別のアカウントに登録されています。キャンセルすると記録の入力に戻れます。"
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
}

actor AuthenticationSession {
    private enum Operation {
        case openScan
        case signInApple
        case linkApple
    }

    private struct InFlight {
        let id: UUID
        let operation: Operation
        let result: Task<AuthOwner, Error>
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

        return try await run(.signInApple) { [backend] in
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
            return try await inFlight.result.value
        }

        return try await run(.openScan) { [backend] in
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
        return try await run(.linkApple) { [backend] in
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

    private func run(
        _ operation: Operation,
        work: @escaping @Sendable () async throws -> AuthOwner
    ) async throws -> AuthOwner {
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
