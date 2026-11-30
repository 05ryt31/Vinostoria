import Observation
import SwiftUI

@MainActor
@Observable
final class QuickRecordDraft {
    let gate: RecordSaveGate
    let day = WineRecordDay()
    var rating: WineRating?
    var bodyWeight: Double?
    var mouthfeel: Double?
    var acidity: Double?
    var note = ""

    init(authentication: AuthenticationSession) {
        gate = RecordSaveGate(authentication: authentication)
    }

    var tasting: WineRecordTasting? {
        WineRecordTasting(rating: rating, bodyWeight: bodyWeight, mouthfeel: mouthfeel, acidity: acidity, note: note)
    }
}

struct QuickRecordView: View {
    let photo: ScanPhoto
    let wine: ScannedWineIdentity
    let storyID: UUID?
    @Bindable var draft: QuickRecordDraft
    let save: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord
    let onSaved: (WineRecord) -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                wineHeader
                tastingForm
                    .disabled(draft.gate.isBusy)

                RecordSaveButton(gate: draft.gate, draft: photo.saveDraft, isReady: draft.tasting != nil) { authorization in
                    guard let tasting = draft.tasting else { throw AuthenticationFailure.saveFailed }
                    let request = WineRecordRequest(
                        photo: photo, identity: wine.recordIdentity, storyID: storyID, tasting: tasting, day: draft.day
                    )
                    let record = try await save(request, authorization)
                    onSaved(record)
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top) { controls }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.canvas.ignoresSafeArea())
    }

    private var wineHeader: some View {
        HStack(spacing: 12) {
            ScannedBottleImage(photo: photo)
                .frame(width: 52, height: 96)
            VStack(alignment: .leading, spacing: 4) {
                Text(wine.producer)
                    .font(.subheadline)
                    .foregroundStyle(Brand.mutedInk)
                Text(wine.wineName)
                    .font(Brand.heading(.title3))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("record.wineHeader")
            }
        }
    }

    private var tastingForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("星評価")
                    .font(.headline)
                    .accessibilityHidden(true)
                RatingStars(rating: $draft.rating)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("任意")
                    .font(.subheadline)
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityAddTraits(.isHeader)
                SliderRow(title: "重さ", lowerLabel: "軽い", upperLabel: "重い", value: $draft.bodyWeight)
                SliderRow(title: "口あたり", lowerLabel: "すっきり", upperLabel: "まろやか", value: $draft.mouthfeel)
                SliderRow(title: "酸味", lowerLabel: "弱い", upperLabel: "強い", value: $draft.acidity)
                TextField("1行メモ", text: Binding(
                    get: { draft.note },
                    set: { draft.note = WineRecordTasting.singleLineNote($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("record.note")
            }
        }
    }

    private var controls: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("戻る")
            .accessibilityIdentifier("record.back")
            Spacer()
            ScanCloseButton(action: onClose)
        }
        .disabled(draft.gate.isBusy)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Brand.canvas)
    }
}
