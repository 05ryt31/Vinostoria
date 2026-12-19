import AuthenticationServices
import CryptoKit
import Security
import SwiftUI

struct AppleAuthorizationButton: View {
    enum Failure: Error {
        case canceled
        case failed
    }

    private enum Phase {
        case preparing
        case ready(AppleSignInNonce)
        case authorizing(AppleSignInNonce)
        case verifying
        case unavailable

        var challenge: AppleSignInNonce? {
            switch self {
            case .ready(let challenge), .authorizing(let challenge):
                challenge
            case .preparing, .verifying, .unavailable:
                nil
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var phase: Phase = .preparing
    let onResult: @MainActor (Result<AppleIdentity, Failure>) async -> Void

    var body: some View {
        Group {
            if let nonce = phase.challenge {
                SignInWithAppleButton(.continue) { request in
                    phase = .authorizing(nonce)
                    request.nonce = nonce.hashed
                    request.requestedScopes = [.email]
                } onCompletion: { result in
                    finish(result, with: nonce)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 52)
                .disabled(isAuthorizing)
                .accessibilityIdentifier("auth.apple")
            } else if case .preparing = phase {
                ProgressView("サインインを準備しています")
                    .onAppear {
                        if case .preparing = phase { prepare() }
                    }
            } else if case .verifying = phase {
                ProgressView("サインインを確認しています")
            } else if case .unavailable = phase {
                Button("もう一度試す", action: prepare)
                    .buttonStyle(.glass)
            }
        }
    }

    private var isAuthorizing: Bool {
        if case .authorizing = phase { return true }
        return false
    }

    private func prepare() {
        do {
            phase = .ready(try AppleSignInNonce.generate())
        } catch {
            phase = .unavailable
            Task { await onResult(.failure(.failed)) }
        }
    }

    private func finish(_ result: Result<ASAuthorization, Error>, with nonce: AppleSignInNonce) {
        guard case .authorizing(let active) = phase, active == nonce else { return }
        phase = .verifying

        let identity: Result<AppleIdentity, Failure>
        switch result {
        case .failure(let error):
            identity = .failure((error as? ASAuthorizationError)?.code == .canceled ? .canceled : .failed)
        case .success(let authorization):
            if let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
               let data = credential.identityToken,
               let token = String(data: data, encoding: .utf8), !token.isEmpty,
               !credential.user.isEmpty {
                identity = .success(AppleIdentity(
                    token: token,
                    nonce: nonce.raw,
                    appleUserID: credential.user,
                    authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
                ))
            } else {
                identity = .failure(.failed)
            }
        }

        Task {
            await onResult(identity)
            prepare()
        }
    }
}

struct AppleSignInNonce: Equatable {
    let raw: String

    var hashed: String {
        SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func generate() throws -> Self {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw AuthenticationFailure.appleAuthorizationFailed
        }
        return Self(raw: bytes.map { String(format: "%02x", $0) }.joined())
    }
}
