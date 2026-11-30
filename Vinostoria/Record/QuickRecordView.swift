import SwiftUI

struct QuickRecordView: View {
    let photo: ScanPhoto
    let wine: ScannedWineIdentity
    let storyID: UUID?
    let save: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord
    let onSaved: (WineRecord) -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    @State private var gate: RecordSaveGate
    @State private var day = WineRecordDay()
    @State private var rating: WineRating?
    @State private var bodyWeight: Double?
    @State private var mouthfeel: Double?
    @State private var acidity: Double?
    @State private var note = ""

    init(
        photo: ScanPhoto,
        wine: ScannedWineIdentity,
        storyID: UUID?,
        authentication: AuthenticationSession,
        save: @escaping @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord,
        onSaved: @escaping (WineRecord) -> Void,
        onBack: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.photo = photo
        self.wine = wine
        self.storyID = storyID
        self.save = save
        self.onSaved = onSaved
        self.onBack = onBack
        self.onClose = onClose
        _gate = State(initialValue: RecordSaveGate(authentication: authentication))
    }

    var body: some View {
        let tasting = WineRecordTasting(
            rating: rating, bodyWeight: bodyWeight, mouthfeel: mouthfeel, acidity: acidity, note: note
        )
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                wineHeader
                tastingForm
                    .disabled(gate.isBusy)

                RecordSaveButton(gate: gate, draft: photo.saveDraft, isReady: tasting != nil) { authorization in
                    guard let tasting else { throw AuthenticationFailure.saveFailed }
                    let request = WineRecordRequest(
                        photo: photo, identity: wine.recordIdentity, storyID: storyID, tasting: tasting, day: day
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
            }
        }
        .accessibilityIdentifier("record.wineHeader")
    }

    private var tastingForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("星評価")
                    .font(.headline)
                    .accessibilityHidden(true)
                RatingStars(rating: $rating)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("任意")
                    .font(.subheadline)
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityAddTraits(.isHeader)
                SliderRow(title: "重さ", lowerLabel: "軽い", upperLabel: "重い", value: $bodyWeight)
                SliderRow(title: "口あたり", lowerLabel: "すっきり", upperLabel: "まろやか", value: $mouthfeel)
                SliderRow(title: "酸味", lowerLabel: "弱い", upperLabel: "強い", value: $acidity)
                TextField("1行メモ", text: Binding(
                    get: { note },
                    set: { note = WineRecordTasting.singleLineNote($0) }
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
        .disabled(gate.isBusy)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Brand.canvas)
    }
}
