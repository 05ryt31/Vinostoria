import SwiftUI
import UIKit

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
        let owner: AuthOwner?
        let name: String?
    }

    let owner: AuthOwner?
    let canUseDeviceNickname: Bool
    let readRevision: Int
    let loadProfile: @Sendable (AuthOwner) async throws -> AccountProfile
    let saveDisplayName: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    @AppStorage(AccountDisplayName.deviceStorageKey) private var deviceNickname: String?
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
                    if owner?.isAnonymous == false {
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

            if canUseDeviceNickname {
                nameEditButton(name: deviceNickname, owner: nil)
            } else if let owner, !owner.isAnonymous, case .loaded(let profile) = state {
                nameEditButton(name: profile.displayName, owner: owner)
            } else if case .failed = state {
                Button("再試行") { retry += 1 }
                    .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .paperCard()
        .task(id: Request(revision: readRevision, retry: retry)) { await refresh() }
        .sheet(item: $nameEdit) { edit in
            DisplayNameEditor(displayName: edit.name) { displayName in
                guard let owner = edit.owner else {
                    deviceNickname = displayName.value
                    return
                }
                try await saveDisplayName(owner, displayName)
                try Task.checkCancellation()
                if case .loaded(let profile) = state {
                    state = .loaded(AccountProfile(displayName: displayName.value, recordCount: profile.recordCount))
                }
                retry += 1
            }
        }
    }

    private func nameEditButton(name: String?, owner: AuthOwner?) -> some View {
        Button(name == nil ? "表示名を設定" : "表示名を編集") {
            nameEdit = NameEdit(owner: owner, name: name ?? deviceNickname)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .accessibilityIdentifier("account.editDisplayName")
    }

    private var title: String {
        if canUseDeviceNickname {
            return deviceNickname ?? (owner?.isAnonymous == true ? "ゲスト" : "名前は未設定")
        }
        if case .loaded(let profile) = state { return profile.displayName ?? "名前は未設定" }
        return "プロフィール"
    }

    private func refresh() async {
        guard let owner, !owner.isAnonymous else { return }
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

@MainActor
@Observable
private final class DisplayNameDraft {
    var input: String

    init(_ displayName: String?) {
        input = displayName ?? ""
    }

    var validatedName: AccountDisplayName? { AccountDisplayName(input) }
}

private struct DisplayNameEditor: View {
    let save: (AccountDisplayName) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var editingField: UITextField?
    @State private var draft: DisplayNameDraft
    @State private var saveAfterEditing = false
    @State private var saving = false
    @State private var failed = false

    private var isSubmitting: Bool { saving || saveAfterEditing }

    init(displayName: String?, save: @escaping (AccountDisplayName) async throws -> Void) {
        self.save = save
        _draft = State(initialValue: DisplayNameDraft(displayName))
    }

    var body: some View {
        @Bindable var draft = draft
        NavigationStack {
            Form {
                Section {
                    TextField("表示名", text: $draft.input)
                        .textContentType(.nickname)
                        .autocorrectionDisabled()
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .disabled(saving)
                        .onSubmit(requestSave)
                        .accessibilityIdentifier("account.displayNameInput")
                    if !draft.input.isEmpty {
                        Button("表示名を消す") { draft.input = "" }
                            .disabled(saving)
                            .accessibilityIdentifier("account.clearDisplayName")
                    }
                } footer: {
                    Text(draft.validatedName == nil ? "表示名は1行、\(AccountDisplayName.maxLength)文字以内で入力してください。" : "表示名は任意です。")
                }
                if failed {
                    Text("表示名の更新を確認できませんでした。もう一度お試しください。")
                        .font(.footnote)
                }
            }
            .navigationTitle("表示名")
            .navigationBarTitleDisplayMode(.inline)
            .background(Brand.canvas)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: requestSave)
                        .disabled(draft.validatedName == nil || isSubmitting)
                        .accessibilityIdentifier("account.saveDisplayName")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { event in
            guard let field = event.object as? UITextField, field.textContentType == .nickname else { return }
            editingField = field
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { event in
            if event.object as? UITextField === editingField { editingField = nil }
        }
        .onChange(of: nameFocused) { _, focused in
            guard !focused, saveAfterEditing else { return }
            saveAfterEditing = false
            startSaving()
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    private func requestSave() {
        guard !isSubmitting else { return }
        if nameFocused, let field = editingField {
            field.unmarkText()
            let input = field.text ?? draft.input
            nameFocused = false
            startSaving(input)
        } else if nameFocused {
            saveAfterEditing = true
            nameFocused = false
        } else {
            startSaving()
        }
    }

    private func startSaving(_ committedInput: String? = nil) {
        let input = committedInput ?? draft.input
        guard let name = AccountDisplayName(input) else { return }
        failed = false
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(name)
                dismiss()
            } catch {
                draft.input = input
                failed = true
            }
        }
    }
}
