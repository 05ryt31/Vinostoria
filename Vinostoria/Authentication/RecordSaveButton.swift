import SwiftUI

struct RecordSaveButton: View {
    private let ownerID: UUID
    private let save: @MainActor (UUID) async throws -> Void
    @State private var gate: RecordSaveGate

    init(authentication: AuthenticationSession, ownerID: UUID, save: @escaping @MainActor (UUID) async throws -> Void) {
        self.ownerID = ownerID
        self.save = save
        _gate = State(initialValue: RecordSaveGate(authentication: authentication))
    }

    var body: some View {
        Button("記録を保存") {
            Task { await gate.requestSave(ownerID: ownerID, perform: save) }
        }
        .buttonStyle(.glassProminent)
        .disabled(gate.isBusy)
        .sheet(item: prompt) { request in
            SaveLoginPrompt(gate: gate, request: request)
                .interactiveDismissDisabled(gate.isLinking)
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
                    gate.cancelPrompt(request.id)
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
    let request: RecordSaveGate.Prompt

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("ワインの記録を保存")
                        .font(Brand.heading(.title2))
                        .foregroundStyle(Brand.primaryInk)
                        .accessibilityAddTraits(.isHeader)
                    Text("Appleアカウントでサインインすると、このワインをコレクションに保存できます。")
                        .foregroundStyle(Brand.mutedInk)
                    if let failure = gate.failure {
                        Text(failure.message)
                            .font(.footnote)
                            .foregroundStyle(Brand.primaryInk)
                    }

                    AppleAuthorizationButton { result in
                        switch result {
                        case .success(let identity):
                            await gate.authorize(request.id, with: identity)
                        case .failure(.canceled):
                            gate.cancelPrompt(request.id)
                        case .failure(.failed):
                            gate.reportAppleFailure(request.id)
                        }
                    }
                }
                .padding(24)
            }
            .background(Brand.canvas, ignoresSafeAreaEdges: .all)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { gate.cancelPrompt(request.id) }
                        .disabled(gate.isLinking)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
