import SwiftUI

struct MyPageSignInSection: View {
    private enum State {
        case loading
        case signedOut(AuthenticationFailure?)
        case owner(AuthOwner)
        case unavailable(AuthenticationFailure)
    }

    let authentication: AuthenticationSession
    let scanOwnerID: UUID?
    @State private var state: State = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView("利用状況を確認しています")
            case .signedOut(let failure):
                VStack(spacing: 12) {
                    Text("Appleアカウントでサインインできます。")
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityIdentifier("account.signedOut")
                    if let failure {
                        Text(failure.message)
                            .font(.footnote)
                            .foregroundStyle(Brand.primaryInk)
                    }
                    AppleAuthorizationButton(onResult: authorize)
                }
            case .owner(let owner):
                if owner.isAnonymous {
                    Text("ゲストで利用中です。記録の保存時にAppleでサインインできます。")
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityIdentifier("account.guest")
                } else {
                    Text("Appleでサインイン済みです。")
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityIdentifier("account.member")
                }
            case .unavailable(let failure):
                VStack(spacing: 12) {
                    Text(failure.message)
                        .foregroundStyle(Brand.mutedInk)
                    Button("再試行") { Task { await refresh() } }
                        .buttonStyle(.glass)
                }
            }
        }
        .multilineTextAlignment(.center)
        .task(id: scanOwnerID) { await refresh() }
    }

    private func refresh(signedOutFailure: AuthenticationFailure? = nil) async {
        do {
            let owner = try await authentication.currentOwner()
            guard !Task.isCancelled else { return }
            state = owner.map(State.owner) ?? .signedOut(signedOutFailure)
        } catch {
            guard !Task.isCancelled else { return }
            state = .unavailable(error as? AuthenticationFailure ?? .serviceUnavailable)
        }
    }

    private func authorize(_ result: Result<AppleIdentity, AppleAuthorizationButton.Failure>) async {
        switch result {
        case .failure(.canceled):
            return
        case .failure(.failed):
            await refresh(signedOutFailure: .appleAuthorizationFailed)
        case .success(let identity):
            do {
                state = .owner(try await authentication.signInApple(identity))
            } catch {
                await refresh(signedOutFailure: error as? AuthenticationFailure ?? .appleAuthorizationFailed)
            }
        }
    }
}
