import Observation
import SwiftUI

struct BottleScanFlow: View {
    private enum Phase {
        case capturing
        case reviewing(ScanPhoto)
        case identifying(ScanPhoto)
        case choosing(ScanPhoto, WineIdentificationFallback)
        case entering(ScanPhoto, WineIdentificationFallback, route: ManualEntryRoute)
        case story(ScanPhoto, ScannedWineIdentity)
        case tasting(ScanTastingHandoff, QuickRecordDraft)
        case recording(ScanTastingHandoff, QuickRecordDraft)
        case saved(ScanTastingHandoff, WineRecord)
        case recordDetail(ScanTastingHandoff, WineRecord)
    }

    private enum ManualEntryRoute: Hashable {
        case unmatched
        case confirmingCandidate(UUID)
    }

    private enum ManualEntryAction {
        case backToCandidates
        case confirm
    }

    let ownerID: UUID
    let identification: WineIdentificationService
    let loadStory: @Sendable (WineStoryLookup) async throws -> WineStoryEdition?
    let authentication: AuthenticationSession
    let saveRecord: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadBottlePhoto: @Sendable (String, UUID) async throws -> Data
    let loadRecordDetail: @Sendable (UUID, UUID) async throws -> WineRecordDetail
    let loadSavedStory: @Sendable (WineRecord) async throws -> SavedWineStory?
    let onRecordSaved: () -> Void
    let onShowMap: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: ScanMode = .bottle
    @State private var phase: Phase = .capturing
    @State private var manualFields: [ManualEntryRoute: ManualScanWineFields] = [:]
    @FocusState private var focusedManualField: ManualEntryField?
    @State private var pendingManualAction: ManualEntryAction?

    var body: some View {
        switch phase {
        case .capturing:
            ScanScreen(ownerID: ownerID, mode: $mode) { photo in
                manualFields.removeAll()
                phase = .reviewing(photo)
            }
        case .reviewing(let photo):
            ScanPhotoReview(photo: photo) {
                phase = .identifying(photo)
            } retake: {
                phase = .capturing
            }
        case .identifying(let photo):
            ProgressView("ワインを特定しています")
                .accessibilityIdentifier("scan.identifying")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top) { navigationBar() }
                .background(Brand.canvas.ignoresSafeArea())
                .task(id: photo.id) { await identify(photo) }
        case .choosing(let photo, let fallback):
            page("ワインの候補", id: "scan.candidates") {
                Text("写真のラベルと見比べて、合うワインを選んでください。")
                    .foregroundStyle(Brand.mutedInk)
                bottleImage(photo)
                ForEach(fallback.candidates) { candidate in
                    let suggestedDraft = fallback.draftForVintageConfirmation(from: candidate)
                    Button {
                        if let suggestedDraft {
                            openManualEntry(photo, fallback, route: .confirmingCandidate(candidate.id), prefill: suggestedDraft)
                        } else {
                            phase = .story(photo, .catalog(candidate))
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                ScanWineDetails(wine: .catalog(candidate), titleStyle: .headline)
                                if let year = suggestedDraft?.vintage {
                                    Text("読み取った年は\(year, format: .number.grouping(.never))年")
                                        .font(.footnote)
                                        .foregroundStyle(Brand.mutedInk)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Brand.mutedInk)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("scan.candidate.\(candidate.id.uuidString.lowercased())")
                }
                Button("どれも違う（手入力する）") {
                    openManualEntry(photo, fallback)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("scan.manual")
            }
        case .entering(let photo, let fallback, let route):
            let backToCandidates: (() -> Void)? = fallback.candidates.isEmpty ? nil : {
                finishManualEditing(with: .backToCandidates)
            }
            page("ワインの名前を入力", id: "scan.manualEntry", backToCandidates: backToCandidates) {
                switch (fallback.reason, route) {
                case (.uncertain, .unmatched) where fallback.candidates.isEmpty:
                    Text("一致するワインが見つかりませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                case (.unreadable, _):
                    Text("ラベルの文字を読み取れませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                case (.unavailable, _):
                    Text("ワインを照合できませんでした。写真を見ながら入力できます。")
                        .foregroundStyle(Brand.mutedInk)
                case (.uncertain, .confirmingCandidate):
                    if fallback.reading?.vintage == nil {
                        Text("ラベルを見て、収穫年が分かれば入力してください。")
                            .foregroundStyle(Brand.mutedInk)
                    } else {
                        Text("ラベルから読み取った年と、候補の年が異なります。写真を見ながら確認してください。")
                            .foregroundStyle(Brand.mutedInk)
                    }
                case (.uncertain, .unmatched):
                    EmptyView()
                }
                bottleImage(photo)
                if let fields = manualFields[route] {
                    ManualScanWineForm(
                        fields: fields,
                        focus: $focusedManualField,
                        nameHints: fallback.reading?.nameHints ?? []
                    ) {
                        finishManualEditing(with: .confirm)
                    }
                }
            }
            .onChange(of: focusedManualField) { _, focusedField in
                guard let pendingManualAction else { return }
                self.pendingManualAction = nil
                if focusedField == nil {
                    applyManualAction(pendingManualAction)
                }
            }
        case .story(let photo, let wine):
            ScanStoryReader(photo: photo, wine: wine, loadStory: loadStory) { handoff in
                phase = .tasting(handoff, QuickRecordDraft(authentication: authentication))
            }
            .safeAreaInset(edge: .top) { navigationBar() }
            .background(Brand.canvas.ignoresSafeArea())
        case .tasting(let handoff, let draft):
            page("飲んでみる", id: "scan.tasting") {
                bottleImage(handoff.photo)
                ScanWineDetails(wine: handoff.wine, titleStyle: .title2)
                if let focus = handoff.tastingFocus {
                    TastingFocusCard(text: focus)
                }
                Button {
                    phase = .recording(handoff, draft)
                } label: {
                    Text("記録する")
                        .foregroundStyle(Brand.burgundy)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Brand.gold)
                .accessibilityIdentifier("scan.beginRecord")
            }
        case .recording(let handoff, let draft):
            QuickRecordView(
                photo: handoff.photo,
                wine: handoff.wine,
                storyID: handoff.storyID,
                draft: draft,
                save: saveRecord,
                onSaved: { record in
                    onRecordSaved()
                    phase = .saved(handoff, record)
                },
                onBack: { phase = .tasting(handoff, draft) },
                onClose: { dismiss() }
            )
        case .saved(let handoff, let record):
            page("記録しました", id: "record.saved") {
                bottleImage(handoff.photo)
                ScanWineDetails(wine: handoff.wine, titleStyle: .title2)
                DiscoveryResultView(
                    record: record,
                    discover: discover,
                    loadPhoto: loadBottlePhoto,
                    onShowRecord: { phase = .recordDetail(handoff, record) },
                    onShowMap: onShowMap
                )
            }
        case .recordDetail(let handoff, let record):
            RecordDetailView(
                recordID: record.id,
                ownerID: record.ownerID,
                scanPhoto: handoff.photo,
                loadDetail: loadRecordDetail,
                loadStory: loadSavedStory,
                loadPhoto: loadBottlePhoto,
                discover: discover
            )
            .safeAreaInset(edge: .top) {
                navigationBar(
                    back: { phase = .saved(handoff, record) },
                    backLabel: "保存結果に戻る",
                    backID: "record.backToDiscovery"
                )
            }
        }
    }

    private func navigationBar(
        back: (() -> Void)? = nil,
        backLabel: LocalizedStringKey = "候補に戻る",
        backID: String = "scan.backToCandidates"
    ) -> some View {
        HStack {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.backward")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(backLabel)
                .accessibilityIdentifier(backID)
            }
            Spacer()
            ScanCloseButton { dismiss() }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Brand.canvas)
    }

    private func page<Content: View>(
        _ title: LocalizedStringKey,
        id: String,
        backToCandidates: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(Brand.heading(.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(id)
                content()
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top) { navigationBar(back: backToCandidates) }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.canvas.ignoresSafeArea())
    }

    private func bottleImage(_ photo: ScanPhoto) -> some View {
        ScannedBottleImage(photo: photo)
            .frame(maxWidth: .infinity)
            .frame(height: 124)
    }

    private func openManualEntry(
        _ photo: ScanPhoto,
        _ fallback: WineIdentificationFallback,
        route: ManualEntryRoute = .unmatched,
        prefill: ManualScanWineDraft? = nil
    ) {
        if manualFields[route] == nil {
            manualFields[route] = ManualScanWineFields(prefill ?? fallback.manualDraft)
        }
        phase = .entering(photo, fallback, route: route)
    }

    private func finishManualEditing(with action: ManualEntryAction) {
        guard pendingManualAction == nil else { return }
        if focusedManualField == nil {
            applyManualAction(action)
        } else {
            pendingManualAction = action
            focusedManualField = nil
        }
    }

    private func applyManualAction(_ action: ManualEntryAction) {
        guard case .entering(let photo, let fallback, let route) = phase else { return }
        switch action {
        case .backToCandidates:
            phase = .choosing(photo, fallback)
        case .confirm:
            guard let wine = manualFields[route]?.validatedWine else { return }
            let identity: ScannedWineIdentity = switch route {
            case .unmatched: .manual(wine)
            case .confirmingCandidate(let id): fallback.confirm(wine, for: id)
            }
            phase = .story(photo, identity)
        }
    }

    private func identify(_ photo: ScanPhoto) async {
        guard let result = try? await identification.identify(photo), !Task.isCancelled,
              case .identifying(let active) = phase, active.id == photo.id else { return }

        switch result {
        case .exact(let wine):
            phase = .story(photo, .catalog(wine))
        case .needsInput(let fallback):
            if fallback.candidates.isEmpty {
                openManualEntry(photo, fallback)
            } else {
                phase = .choosing(photo, fallback)
            }
        }
    }
}

struct ScanWineDetails: View {
    let wine: ScannedWineIdentity
    let titleStyle: Font.TextStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(wine.producer)
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            Text(wine.wineName)
                .font(Brand.heading(titleStyle))
                .foregroundStyle(Brand.primaryInk)
            HStack {
                if let region = wine.region { Text(region) }
                switch wine.vintage {
                case .year(let year):
                    Text("\(year, format: .number.grouping(.never))年")
                case .nonVintage:
                    Text("収穫年の表記なし")
                case .unknown:
                    EmptyView()
                }
            }
            .font(.footnote)
            .foregroundStyle(Brand.mutedInk)
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
@Observable
private final class ManualScanWineFields {
    var wineName: String
    var producer: String
    var vintage: String
    var isNonVintage = false

    init(_ draft: ManualScanWineDraft) {
        wineName = draft.wineName
        producer = draft.producer
        vintage = draft.vintage.map(String.init) ?? ""
    }

    var validatedWine: ManualScanWine? {
        ManualScanWine(wineName: wineName, producer: producer, vintageText: vintage, isNonVintage: isNonVintage)
    }
}

private enum ManualEntryField: Hashable {
    case wineName
    case producer
    case vintage
}

private struct ManualScanWineForm: View {
    @Bindable var fields: ManualScanWineFields
    let focus: FocusState<ManualEntryField?>.Binding
    let nameHints: [String]
    let confirm: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            field("ワイン名", text: $fields.wineName, id: "scan.wineName")
                .focused(focus, equals: .wineName)
            field("生産者", text: $fields.producer, id: "scan.producer")
                .focused(focus, equals: .producer)
            if !fields.isNonVintage {
                field("収穫年（任意）", text: $fields.vintage, id: "scan.vintage")
                    .keyboardType(.numberPad)
                    .focused(focus, equals: .vintage)
            }
            Toggle("ラベルに収穫年の表記がない", isOn: $fields.isNonVintage)
                .accessibilityIdentifier("scan.nonVintage")
            if !nameHints.isEmpty {
                Menu("ラベルで読み取れた文字") {
                    ForEach(nameHints, id: \.self) { hint in
                        Menu(hint) {
                            Button("ワイン名に入れる") { fields.wineName = hint }
                            Button("生産者に入れる") { fields.producer = hint }
                        }
                    }
                }
                .font(.subheadline)
                .accessibilityIdentifier("scan.ocrSuggestions")
            }
            Button(action: confirm) {
                Text("このワインで続ける")
                    .foregroundStyle(Brand.burgundy)
            }
            .buttonStyle(.glassProminent)
            .tint(Brand.gold)
            .disabled(fields.validatedWine == nil)
            .accessibilityIdentifier("scan.confirmManual")
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .accessibilityHidden(true)
            TextField("", text: text)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
    }
}
