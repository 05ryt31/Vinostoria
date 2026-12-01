import SwiftUI

struct MyPageProfileHeader: View {
    private enum LoadState {
        case loading
        case loaded(AccountProfile)
        case failed
    }

    private struct Request: Equatable {
        let revision: Int
        let retry: Int
    }

    private struct NameEdit: Identifiable {
        let id = UUID()
        let owner: AuthOwner
        let name: String?
    }

    let owner: AuthOwner?
    let readRevision: Int
    let loadProfile: @Sendable (AuthOwner) async throws -> AccountProfile
    let saveDisplayName: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    @State private var state: LoadState = .loading
    @State private var retry = 0
    @State private var nameEdit: NameEdit?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Brand.heading(.title2))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("account.profileName")
                    if owner != nil {
                        switch state {
                        case .loading:
                            ProgressView()
                                .accessibilityLabel("記録本数を確認中")
                        case .loaded(let profile):
                            Text("記録したワイン \(profile.recordCount)本")
                                .font(.subheadline)
                                .foregroundStyle(Brand.mutedInk)
                                .accessibilityIdentifier("account.recordCount")
                        case .failed:
                            Text("プロフィールを読み込めませんでした。")
                                .font(.footnote)
                                .foregroundStyle(Brand.mutedInk)
                        }
                    }
                }
            }

            if let owner, !owner.isAnonymous, case .loaded(let profile) = state {
                Button(profile.displayName == nil ? "表示名を設定" : "表示名を編集") {
                    nameEdit = NameEdit(owner: owner, name: profile.displayName)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("account.editDisplayName")
            } else if case .failed = state {
                Button("再試行") { retry += 1 }
                    .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
        .task(id: Request(revision: readRevision, retry: retry)) { await refresh() }
        .sheet(item: $nameEdit) { edit in
            DisplayNameEditor(displayName: edit.name) { displayName in
                try await saveDisplayName(edit.owner, displayName)
                try Task.checkCancellation()
                if case .loaded(let profile) = state {
                    state = .loaded(AccountProfile(displayName: displayName.value, recordCount: profile.recordCount))
                }
                retry += 1
            }
        }
    }

    private var title: String {
        if owner?.isAnonymous == true { return "ゲスト" }
        if case .loaded(let profile) = state, let name = profile.displayName { return name }
        return "プロフィール"
    }

    private func refresh() async {
        guard let owner else { return }
        state = .loading
        do {
            let profile = try await loadProfile(owner)
            try Task.checkCancellation()
            state = .loaded(profile)
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}

private struct DisplayNameEditor: View {
    let save: (AccountDisplayName) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var saving = false
    @State private var failed = false

    init(displayName: String?, save: @escaping (AccountDisplayName) async throws -> Void) {
        self.save = save
        _input = State(initialValue: displayName ?? "")
    }

    var body: some View {
        let name = AccountDisplayName(input)
        NavigationStack {
            Form {
                Section {
                    TextField("表示名", text: $input)
                        .textContentType(.nickname)
                        .submitLabel(.done)
                        .disabled(saving)
                        .onSubmit { if let name { startSaving(name) } }
                        .accessibilityIdentifier("account.displayNameInput")
                    if !input.isEmpty {
                        Button("表示名を消す") { input = "" }
                            .disabled(saving)
                            .accessibilityIdentifier("account.clearDisplayName")
                    }
                } footer: {
                    Text(name == nil ? "表示名は1行、\(AccountDisplayName.maxLength)文字以内で入力してください。" : "表示名は任意です。")
                }
                if failed {
                    Text("表示名を保存できませんでした。もう一度お試しください。")
                        .font(.footnote)
                }
            }
            .navigationTitle("表示名")
            .navigationBarTitleDisplayMode(.inline)
            .background(Brand.canvas)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { if let name { startSaving(name) } }
                        .disabled(name == nil || saving)
                        .accessibilityIdentifier("account.saveDisplayName")
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func startSaving(_ name: AccountDisplayName) {
        guard !saving else { return }
        failed = false
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(name)
                dismiss()
            } catch {
                failed = true
            }
        }
    }
}
