import SwiftUI

struct RecordSaveButton: View {
    private let draft: RecordSaveDraft
    private let save: @MainActor (RecordSaveAuthorization) async throws -> Void
    @State private var gate: RecordSaveGate

    init(
        authentication: AuthenticationSession,
        draft: RecordSaveDraft,
        save: @escaping @MainActor (RecordSaveAuthorization) async throws -> Void
    ) {
        self.draft = draft
        self.save = save
        _gate = State(initialValue: RecordSaveGate(authentication: authentication))
    }

    var body: some View {
        Button("記録を保存") {
            Task { await gate.requestSave(draft: draft, perform: save) }
        }
        .buttonStyle(.glassProminent)
        .disabled(gate.isBusy)
        .sheet(item: prompt) { request in
            SaveLoginPrompt(gate: gate, promptID: request.id)
                .interactiveDismissDisabled(gate.isAuthorizing)
        }
        .alert("記録を保存できませんでした", isPresented: showsFailure) {
            Button("閉じる", role: .cancel) { gate.clearFailure() }
        } message: {
            if let failure = gate.failure { Text(failure.message) }
        }
    }

    private var prompt: Binding<RecordSaveGate.Prompt?> {
        Binding(
            get: { gate.prompt },
            set: { value in
                if value == nil, let request = gate.prompt {
                    gate.cancelPrompt(request)
                }
            }
        )
    }

    private var showsFailure: Binding<Bool> {
        Binding(
            get: { gate.failure != nil && gate.prompt == nil },
            set: { if !$0 { gate.clearFailure() } }
        )
    }
}

private struct SaveLoginPrompt: View {
    let gate: RecordSaveGate
    let promptID: UUID

    var body: some View {
        NavigationStack {
            ScrollView {
                if let request = gate.prompt, request.id == promptID {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("ワインの記録を保存")
                            .font(Brand.heading(.title2))
                            .foregroundStyle(Brand.primaryInk)
                            .accessibilityAddTraits(.isHeader)
                        Text(message(for: request.step))
                            .foregroundStyle(Brand.mutedInk)
                        if let failure = gate.failure {
                            Text(failure.message)
                                .font(.footnote)
                                .foregroundStyle(Brand.primaryInk)
                        }
                        action(for: request)
                    }
                    .padding(24)
                }
            }
            .background(Brand.canvas, ignoresSafeAreaEdges: .all)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        if let request = gate.prompt, request.id == promptID {
                            gate.cancelPrompt(request)
                        }
                    }
                    .disabled(gate.isAuthorizing)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func message(for step: RecordSaveGate.Prompt.Step) -> String {
        switch step {
        case .linkApple:
            "Appleアカウントでサインインすると、このワインをコレクションに保存できます。"
        case .confirmExistingAccount:
            "このAppleアカウントは、すでにVinostoriaに登録されています。切り替えると、編集中の1件をそのコレクションに保存します。"
        case .signInExistingAccount:
            "同じAppleアカウントでサインインすると、この記録を保存します。"
        }
    }

    @ViewBuilder
    private func action(for request: RecordSaveGate.Prompt) -> some View {
        if request.step == .confirmExistingAccount {
            Button("既存のアカウントに切り替える") {
                gate.confirmExistingAccount(request)
            }
            .buttonStyle(.glassProminent)
        } else {
            AppleAuthorizationButton { result in
                switch result {
                case .success(let identity):
                    await gate.authorize(request, with: identity)
                case .failure(.canceled):
                    gate.cancelPrompt(request)
                case .failure(.failed):
                    gate.reportAppleFailure(request)
                }
            }
            .id(request.step)
        }
    }
}
