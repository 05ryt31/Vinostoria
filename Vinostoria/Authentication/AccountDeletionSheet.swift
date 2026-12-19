import SwiftUI

/// Confirms and runs account deletion from My Page (concept.md §5.1, Issue #55).
struct AccountDeletionSheet: View {
    private enum Phase: Equatable {
        case confirm(String?)
        case confirmWithoutApple(String?)
        case deleting
        case finished(AppleRevocationOutcome)
    }

    private static let appleSupport = URL(string: "https://support.apple.com/ja-jp/102571")

    let owner: AuthOwner
    let delete: (AccountDeletionRequest) async throws -> AppleRevocationOutcome
    let onDeleted: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .confirm(nil)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .foregroundStyle(Brand.primaryInk)
                .frame(maxWidth: 520, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Brand.canvas, ignoresSafeAreaEdges: .all)
            .navigationTitle("アカウントを削除")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canCancel {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { dismiss() }
                    }
                }
            }
        }
        .interactiveDismissDisabled(phase == .deleting)
        .accessibilityIdentifier("account.deletion")
    }

    private var canCancel: Bool {
        switch phase {
        case .confirm, .confirmWithoutApple: true
        case .deleting, .finished: false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .confirm(let failure):
            deletionScope
            failureMessage(failure)
            if owner.isAnonymous {
                Button("アカウントを削除する", role: .destructive) {
                    Task { await run(.withoutApple) }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("account.deletion.confirm")
            } else {
                Text("本人確認のためにAppleでサインインします。確認が終わると削除を始めます。")
                    .foregroundStyle(Brand.mutedInk)
                AppleAuthorizationButton { result in await authorize(result) }
            }
        case .confirmWithoutApple(let failure):
            failureMessage(failure)
            Text("Apple連携を自動で取り消せない場合も、Vinostoriaのアカウントは削除できます。削除後は、Appleアカウントの設定から「Appleでサインイン」の使用を停止してください。")
                .foregroundStyle(Brand.mutedInk)
            appleSupportLink
            Button("Apple連携を取り消さずに削除する", role: .destructive) {
                Task {
                    await run(AccountDeletionRequest(appleAuthorizationCode: nil, skipAppleRevocation: true))
                }
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityIdentifier("account.deletion.confirmWithoutApple")
        case .deleting:
            ProgressView("削除しています")
                .frame(maxWidth: .infinity)
        case .finished(let outcome):
            Text("アカウントを削除しました。")
                .font(.headline)
                .accessibilityIdentifier("account.deletion.finished")
            if outcome == .skipped {
                Text("Appleアカウントの設定にVinostoriaが残っている場合は、「Appleでサインイン」の使用を停止してください。")
                    .foregroundStyle(Brand.mutedInk)
                appleSupportLink
            }
            Button("閉じる") { dismiss() }
                .buttonStyle(.glass)
                .controlSize(.large)
        }
    }

    private var deletionScope: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("削除すると、次のデータがすべて消えます。元に戻すことはできません。")
            Text("・ワインの記録とボトル写真")
            Text("・スキャンの履歴")
            Text("・図鑑とバッジの取得状況")
            Text(owner.isAnonymous ? "・ゲストの利用状態" : "・アカウントとAppleでのサインイン連携")
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var appleSupportLink: some View {
        if let url = Self.appleSupport {
            Link("「Appleでサインイン」の使用を停止する方法", destination: url)
                .font(.footnote)
        }
    }

    @ViewBuilder
    private func failureMessage(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Brand.primaryInk)
        }
    }

    private func authorize(_ result: Result<AppleIdentity, AppleAuthorizationButton.Failure>) async {
        guard case .confirm = phase else { return }
        switch result {
        case .failure(.canceled):
            phase = .confirm(nil)
        case .failure(.failed):
            phase = .confirmWithoutApple(nil)
        case .success(let identity):
            guard let code = identity.authorizationCode, !code.isEmpty else {
                phase = .confirmWithoutApple(nil)
                return
            }
            await run(AccountDeletionRequest(appleAuthorizationCode: code, skipAppleRevocation: false))
        }
    }

    private func run(_ request: AccountDeletionRequest) async {
        let previous = phase
        phase = .deleting
        do {
            let outcome = try await delete(request)
            phase = .finished(outcome)
            onDeleted()
        } catch AccountDeletionFailure.appleRevocationFailed {
            phase = .confirmWithoutApple(AccountDeletionFailure.appleRevocationFailed.message)
        } catch let failure as AccountDeletionFailure {
            phase = retry(previous, failure.message)
        } catch let failure as AuthenticationFailure {
            phase = retry(previous, failure.message)
        } catch {
            phase = retry(previous, AccountDeletionFailure.unavailable.message)
        }
    }

    private func retry(_ previous: Phase, _ message: String) -> Phase {
        if case .confirmWithoutApple = previous { return .confirmWithoutApple(message) }
        return .confirm(message)
    }
}
