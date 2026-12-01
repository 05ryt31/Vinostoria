import Foundation
import Observation

struct RecordSaveDraft: Equatable, Sendable {
    let id: UUID
    let ownerID: UUID
}

struct RecordSaveAuthorization: Equatable, Sendable {
    let draft: RecordSaveDraft
    let ownerID: UUID

    fileprivate init(draft: RecordSaveDraft, ownerID: UUID) {
        self.draft = draft
        self.ownerID = ownerID
    }
}

@MainActor
@Observable
final class RecordSaveGate {
    struct Prompt: Identifiable, Equatable {
        enum Step: Hashable {
            case linkApple
            case confirmExistingAccount
            case signInExistingAccount
        }

        let id: UUID
        let step: Step
    }

    private struct Save {
        let id = UUID()
        let draft: RecordSaveDraft
        let perform: @MainActor (RecordSaveAuthorization) async throws -> Void

        func prompt(_ step: Prompt.Step) -> Prompt {
            Prompt(id: id, step: step)
        }
    }

    private struct SwitchAccount {
        let save: Save
        let appleUserID: String
    }

    private enum Phase {
        case idle
        case checking
        case waitingForLink(Save)
        case confirmingSwitch(SwitchAccount)
        case waitingForSwitch(SwitchAccount)
        case authorizing(Prompt)
        case saving
    }

    private let authentication: AuthenticationSession
    private var phase: Phase = .idle
    private var retryAuthorization: RecordSaveAuthorization?
    private(set) var failure: AuthenticationFailure?

    init(authentication: AuthenticationSession) {
        self.authentication = authentication
    }

    var prompt: Prompt? {
        switch phase {
        case .waitingForLink(let save):
            save.prompt(.linkApple)
        case .confirmingSwitch(let attempt):
            attempt.save.prompt(.confirmExistingAccount)
        case .waitingForSwitch(let attempt):
            attempt.save.prompt(.signInExistingAccount)
        case .authorizing(let prompt):
            prompt
        case .idle, .checking, .saving:
            nil
        }
    }

    var isBusy: Bool {
        if case .idle = phase { return false }
        return true
    }

    var isAuthorizing: Bool {
        if case .authorizing = phase { return true }
        return false
    }

    func requestSave(
        draft: RecordSaveDraft,
        perform: @escaping @MainActor (RecordSaveAuthorization) async throws -> Void
    ) async {
        guard case .idle = phase else { return }
        let save = Save(draft: draft, perform: perform)
        if retryAuthorization?.draft != draft { retryAuthorization = nil }
        let ownerID = retryAuthorization?.ownerID ?? draft.ownerID
        failure = nil
        phase = .checking

        do {
            let owner = try await authentication.ownerForSave(ownerID)
            if owner.isAnonymous {
                guard owner.id == draft.ownerID else { throw AuthenticationFailure.ownerChanged }
                phase = .waitingForLink(save)
            } else {
                await performSave(save, owner: owner)
            }
        } catch {
            phase = .idle
            failure = error as? AuthenticationFailure ?? .serviceUnavailable
        }
    }

    func confirmExistingAccount(_ request: Prompt) {
        guard prompt == request, case .confirmingSwitch(let attempt) = phase else { return }
        failure = nil
        phase = .waitingForSwitch(attempt)
    }

    func authorize(_ request: Prompt, with identity: AppleIdentity) async {
        guard prompt == request else { return }
        switch phase {
        case .waitingForLink(let save):
            await linkApple(identity, to: save, request: request)
        case .waitingForSwitch(let attempt):
            await switchAccount(attempt, with: identity, request: request)
        default:
            break
        }
    }

    func reportAppleFailure(_ request: Prompt) {
        guard prompt == request else { return }
        switch phase {
        case .waitingForLink, .waitingForSwitch:
            failure = .appleAuthorizationFailed
        default:
            break
        }
    }

    func cancelPrompt(_ request: Prompt) {
        guard prompt == request, !isAuthorizing else { return }
        phase = .idle
        failure = nil
    }

    func clearFailure() {
        failure = nil
    }

    private func linkApple(_ identity: AppleIdentity, to save: Save, request: Prompt) async {
        failure = nil
        phase = .authorizing(request)

        do {
            let owner = try await authentication.linkApple(identity, to: save.draft.ownerID)
            await performSave(save, owner: owner)
        } catch AuthenticationFailure.identityAlreadyLinked {
            phase = .confirmingSwitch(SwitchAccount(save: save, appleUserID: identity.appleUserID))
        } catch {
            phase = .waitingForLink(save)
            failure = error as? AuthenticationFailure ?? .appleAuthorizationFailed
        }
    }

    private func switchAccount(_ attempt: SwitchAccount, with identity: AppleIdentity, request: Prompt) async {
        guard identity.appleUserID == attempt.appleUserID else {
            failure = .appleAccountChanged
            return
        }

        failure = nil
        phase = .authorizing(request)

        do {
            let save = attempt.save
            let owner = try await authentication.switchFromGuest(identity, guestID: save.draft.ownerID)
            retryAuthorization = RecordSaveAuthorization(draft: save.draft, ownerID: owner.id)
            await performSave(save, owner: owner)
        } catch {
            phase = .waitingForSwitch(attempt)
            failure = error as? AuthenticationFailure ?? .appleAuthorizationFailed
        }
    }

    private func performSave(_ save: Save, owner: AuthOwner) async {
        phase = .saving
        defer { phase = .idle }

        let authorization = RecordSaveAuthorization(draft: save.draft, ownerID: owner.id)
        do {
            try await save.perform(authorization)
            if retryAuthorization == authorization { retryAuthorization = nil }
        } catch let error as AuthenticationFailure {
            failure = error
        } catch {
            failure = .saveFailed
        }
    }
}
