import Foundation
import Observation

@MainActor
@Observable
final class RecordSaveGate {
    struct Prompt: Identifiable {
        let id: UUID
    }

    private struct Save {
        let id = UUID()
        let ownerID: UUID
        let perform: @MainActor (UUID) async throws -> Void
    }

    private enum Phase {
        case idle
        case checking
        case waitingForApple(Save)
        case linkingApple(Save)
        case saving
    }

    private let authentication: AuthenticationSession
    private var phase: Phase = .idle
    private(set) var failure: AuthenticationFailure?

    init(authentication: AuthenticationSession) {
        self.authentication = authentication
    }

    var prompt: Prompt? {
        switch phase {
        case .waitingForApple(let save), .linkingApple(let save):
            Prompt(id: save.id)
        case .idle, .checking, .saving:
            nil
        }
    }

    var isBusy: Bool {
        if case .idle = phase { return false }
        return true
    }

    var isLinking: Bool {
        if case .linkingApple = phase { return true }
        return false
    }

    func requestSave(ownerID: UUID, perform: @escaping @MainActor (UUID) async throws -> Void) async {
        guard case .idle = phase else { return }
        let save = Save(ownerID: ownerID, perform: perform)
        failure = nil
        phase = .checking

        do {
            let owner = try await authentication.ownerForSave(ownerID)
            if owner.isAnonymous {
                phase = .waitingForApple(save)
            } else {
                await performSave(save)
            }
        } catch {
            phase = .idle
            failure = error as? AuthenticationFailure ?? .serviceUnavailable
        }
    }

    func authorize(_ promptID: UUID, with identity: AppleIdentity) async {
        guard case .waitingForApple(let save) = phase, save.id == promptID else { return }
        failure = nil
        phase = .linkingApple(save)

        do {
            _ = try await authentication.linkApple(identity, to: save.ownerID)
        } catch {
            phase = .waitingForApple(save)
            failure = error as? AuthenticationFailure ?? .appleAuthorizationFailed
            return
        }

        await performSave(save)
    }

    func reportAppleFailure(_ promptID: UUID) {
        guard case .waitingForApple(let save) = phase, save.id == promptID else { return }
        failure = .appleAuthorizationFailed
    }

    func cancelPrompt(_ promptID: UUID) {
        guard case .waitingForApple(let save) = phase, save.id == promptID else { return }
        phase = .idle
        failure = nil
    }

    func clearFailure() {
        failure = nil
    }

    private func performSave(_ save: Save) async {
        phase = .saving
        defer { phase = .idle }

        do {
            try await save.perform(save.ownerID)
        } catch {
            failure = .saveFailed
        }
    }
}
