import SwiftUI

struct MyPageScreen: View {
    let authentication: AuthenticationSession
    let scanOwnerID: UUID?
    let observedOwnerID: UUID?
    let readRevision: Int
    let loadProfile: @Sendable (AuthOwner) async throws -> AccountProfile
    let saveDisplayName: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    let deleteAccount: @Sendable (AuthOwner, AccountDeletionRequest) async throws -> AppleRevocationOutcome
    let hasConfirmedAge: Bool
    let resolveOwner: () async throws -> AuthOwner?
    let onOwnerResolved: (UUID?) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(AppTab.myPage.title)
                    .font(Brand.heading(.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.myPage")

                MyPageSignInSection(
                    authentication: authentication,
                    scanOwnerID: scanOwnerID,
                    observedOwnerID: observedOwnerID,
                    readRevision: readRevision,
                    loadProfile: loadProfile,
                    saveDisplayName: saveDisplayName,
                    deleteAccount: deleteAccount,
                    resolveOwner: resolveOwner,
                    onOwnerResolved: onOwnerResolved
                )

                VStack(spacing: 12) {
                    statusRow("年齢確認", value: hasConfirmedAge ? "確認済み" : "未確認")
                        .accessibilityIdentifier("account.ageVerification")
                    Divider()
                    statusRow("サブスクリプション", value: "未導入")
                }
                .padding(16)
                .paperCard()

                if let source = URL(string: "https://www.d-i.wine/"),
                   let license = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("一部のカタログ写真の提供元")
                        Link("D-I Wine (d-i.wine)", destination: source)
                        Link("CC BY 4.0", destination: license)
                        Text("切り抜き画像は提供時のまま掲載しています。")
                    }
                    .font(.footnote)
                    .foregroundStyle(Brand.mutedInk)
                }
            }
            .foregroundStyle(Brand.primaryInk)
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
    }

    private func statusRow(_ title: LocalizedStringKey, value: LocalizedStringKey) -> some View {
        LabeledContent(title) {
            Text(value)
                .foregroundStyle(Brand.mutedInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
    }
}

private struct MyPageSignInSection: View {
    private struct GuestSwitch: Hashable {
        let guestID: UUID
        let appleUserID: String
    }

    private enum SignInIntent: Hashable {
        case signedOut
        case linkGuest(UUID)
        case switchGuest(GuestSwitch)
    }

    private enum SessionEnd: Equatable {
        case logOut(UUID)
        case reset

        var title: String {
            switch self {
            case .logOut: "ログアウト"
            case .reset: "サインイン情報をリセット"
            }
        }

        var message: String {
            switch self {
            case .logOut:
                "この端末からログアウトします。保存した記録は、同じアカウントでサインインすると見られます。"
            case .reset:
                "この端末のサインイン情報をリセットします。ゲストで利用中の場合は、その利用状態を引き継げなくなります。"
            }
        }
    }

    private enum AccountState {
        case loading
        case signedOut(AuthenticationFailure?)
        case owner(AuthOwner, AuthenticationFailure?)
        case confirmSwitch(GuestSwitch)
        case switchSignIn(GuestSwitch, AuthenticationFailure?)
        case unavailable(AuthenticationFailure)
    }

    private struct AccountRefresh: Equatable {
        let scanOwnerID: UUID?
        let readRevision: Int
    }

    let authentication: AuthenticationSession
    let scanOwnerID: UUID?
    let observedOwnerID: UUID?
    let readRevision: Int
    let loadProfile: @Sendable (AuthOwner) async throws -> AccountProfile
    let saveDisplayName: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    let deleteAccount: @Sendable (AuthOwner, AccountDeletionRequest) async throws -> AppleRevocationOutcome
    let resolveOwner: () async throws -> AuthOwner?
    let onOwnerResolved: (UUID?) -> Void
    @State private var state: AccountState = .loading
    @State private var sessionEndConfirmation: SessionEnd?
    @State private var signsIn = false
    @State private var deletionOwner: AuthOwner?
    @AppStorage(AccountDisplayName.deviceStorageKey) private var deviceNickname: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MyPageProfileHeader(
                owner: profileOwner,
                canUseDeviceNickname: canUseDeviceNickname,
                readRevision: readRevision,
                loadProfile: loadProfile,
                saveDisplayName: saveDisplayName
            )
            .id(profileOwner)

            VStack(alignment: .leading, spacing: 12) {
                Text("アカウント")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                accountContents
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .paperCard()
        }
        .task(id: AccountRefresh(scanOwnerID: scanOwnerID, readRevision: readRevision)) { await refresh() }
        .confirmationDialog(
            "この端末のサインインを終了しますか？",
            isPresented: confirmsSessionEnd,
            titleVisibility: .visible,
            presenting: sessionEndConfirmation
        ) { request in
            Button(request.title, role: .destructive) { Task { await endSession(request) } }
            Button("キャンセル", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .sheet(item: $deletionOwner) { owner in
            AccountDeletionSheet(owner: owner) { request in
                try await authentication.deleteAccount(owner) { try await deleteAccount(owner, request) }
            } onDeleted: {
                deviceNickname = nil
                state = .signedOut(nil)
                onOwnerResolved(nil)
            }
        }
    }

    private var profileOwner: AuthOwner? {
        guard case .owner(let owner, _) = state, observedOwnerID == owner.id else { return nil }
        return owner
    }

    private var canUseDeviceNickname: Bool {
        switch state {
        case .signedOut: true
        case .owner: profileOwner?.isAnonymous == true
        default: false
        }
    }

    @ViewBuilder
    private var accountContents: some View {
        switch state {
        case .loading:
            ProgressView("利用状況を確認しています")
        case .signedOut(let failure):
            Text("Appleアカウントでサインインできます。")
                .foregroundStyle(Brand.mutedInk)
                .accessibilityIdentifier("account.signedOut")
            failureMessage(failure)
            signInButton(.signedOut)
        case .owner(let owner, let failure):
            if owner.isAnonymous {
                Text("ゲストで利用中です。")
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityIdentifier("account.guest")
                failureMessage(failure)
                signInButton(.linkGuest(owner.id))
                deleteAccountButton(owner)
            } else {
                Text("Appleでサインイン済みです。")
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityIdentifier("account.member")
                failureMessage(failure)
                Button("ログアウト") { sessionEndConfirmation = .logOut(owner.id) }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .accessibilityIdentifier("account.signOut")
                deleteAccountButton(owner)
            }
        case .confirmSwitch(let attempt):
            Text("このAppleアカウントは、すでにVinostoriaに登録されています。切り替えると、これまでのコレクションを開けます。")
                .foregroundStyle(Brand.mutedInk)
            Button("既存のアカウントに切り替える") { state = .switchSignIn(attempt, nil) }
                .buttonStyle(.glassProminent)
            keepUsingGuest(attempt.guestID)
        case .switchSignIn(let attempt, let failure):
            Text("同じAppleアカウントでサインインしてください。")
                .foregroundStyle(Brand.mutedInk)
            failureMessage(failure)
            signInButton(.switchGuest(attempt))
            keepUsingGuest(attempt.guestID)
        case .unavailable(let failure):
            failureMessage(failure)
            Button("再試行") { Task { await refresh() } }
                .buttonStyle(.glass)
            if failure != .configurationUnavailable {
                Button("サインインし直す") { sessionEndConfirmation = .reset }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("account.reset")
            }
        }
    }

    private var signInIntent: SignInIntent? {
        switch state {
        case .signedOut: .signedOut
        case .owner(let owner, _) where owner.isAnonymous: .linkGuest(owner.id)
        case .switchSignIn(let attempt, _): .switchGuest(attempt)
        default: nil
        }
    }

    private var sessionEnd: SessionEnd? {
        switch state {
        case .owner(let owner, _) where !owner.isAnonymous: .logOut(owner.id)
        case .unavailable(let failure) where failure != .configurationUnavailable: .reset
        default: nil
        }
    }

    private var confirmsSessionEnd: Binding<Bool> {
        Binding(
            get: { sessionEndConfirmation != nil },
            set: { if !$0 { sessionEndConfirmation = nil } }
        )
    }

    @ViewBuilder
    private func failureMessage(_ failure: AuthenticationFailure?) -> some View {
        if let failure {
            Text(failure.message)
                .font(.footnote)
                .foregroundStyle(Brand.primaryInk)
        }
    }

    private func signInButton(_ intent: SignInIntent) -> some View {
        AppleAuthorizationButton { result in await authorize(result, intent: intent) }
            .id(intent)
    }

    private func deleteAccountButton(_ owner: AuthOwner) -> some View {
        Button("アカウントを削除", role: .destructive) { deletionOwner = owner }
            .font(.footnote)
            .disabled(signsIn)
            .accessibilityIdentifier("account.delete")
    }

    private func keepUsingGuest(_ guestID: UUID) -> some View {
        Button("ゲストで続ける") {
            state = .owner(AuthOwner(id: guestID, isAnonymous: true), nil)
        }
        .buttonStyle(.glass)
        .disabled(signsIn)
    }

    private func refresh(showing failure: AuthenticationFailure? = nil) async {
        do {
            let owner = try await resolveOwner()
            guard !Task.isCancelled else { return }
            state = owner.map { .owner($0, failure) } ?? .signedOut(failure)
        } catch {
            guard !Task.isCancelled else { return }
            state = .unavailable(error as? AuthenticationFailure ?? .serviceUnavailable)
        }
    }

    private func authorize(
        _ result: Result<AppleIdentity, AppleAuthorizationButton.Failure>,
        intent: SignInIntent
    ) async {
        guard signInIntent == intent, !signsIn else { return }
        switch result {
        case .failure(.canceled):
            return
        case .failure(.failed):
            await showSignInFailure(.appleAuthorizationFailed, intent: intent)
        case .success(let identity):
            signsIn = true
            defer { signsIn = false }
            do {
                let owner: AuthOwner
                switch intent {
                case .signedOut:
                    owner = try await authentication.signInApple(identity)
                case .linkGuest(let guestID):
                    owner = try await authentication.linkApple(identity, to: guestID)
                case .switchGuest(let attempt):
                    guard identity.appleUserID == attempt.appleUserID else {
                        state = .switchSignIn(attempt, .appleAccountChanged)
                        return
                    }
                    owner = try await authentication.switchFromGuest(identity, guestID: attempt.guestID)
                }
                state = .owner(owner, nil)
                onOwnerResolved(owner.id)
            } catch AuthenticationFailure.identityAlreadyLinked {
                if case .linkGuest(let guestID) = intent, signInIntent == intent {
                    state = .confirmSwitch(GuestSwitch(guestID: guestID, appleUserID: identity.appleUserID))
                } else {
                    await showSignInFailure(.identityAlreadyLinked, intent: intent)
                }
            } catch {
                await showSignInFailure(error as? AuthenticationFailure ?? .appleAuthorizationFailed, intent: intent)
            }
        }
    }

    private func showSignInFailure(_ failure: AuthenticationFailure, intent: SignInIntent) async {
        guard signInIntent == intent else { return }
        if case .switchGuest(let attempt) = intent, failure != .ownerChanged, failure != .ownerUnavailable {
            state = .switchSignIn(attempt, failure)
        } else {
            await refresh(showing: failure)
        }
    }

    private func endSession(_ request: SessionEnd) async {
        guard sessionEnd == request else { return }
        state = .loading
        do {
            switch request {
            case .logOut(let ownerID):
                try await authentication.signOut(expectedOwnerID: ownerID)
            case .reset:
                try await authentication.signOut()
            }
            state = .signedOut(nil)
            onOwnerResolved(nil)
        } catch {
            await refresh(showing: error as? AuthenticationFailure ?? .serviceUnavailable)
        }
    }
}
