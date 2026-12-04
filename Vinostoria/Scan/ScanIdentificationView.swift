import Observation
import SwiftUI

struct BottleScanFlow: View {
    private enum Phase {
        case capturing
        case reviewing(ScanPhoto)
        case identifying(ScanPhoto)
        case choosing(ScanPhoto, WineIdentificationFallback)
        case confirmingVintage(ScanPhoto, WineIdentificationFallback, WineCatalogMatch)
        case entering(ScanPhoto, WineIdentificationFallback)
        case story(ScanPhoto, ScannedWineIdentity, resume: StoryReturn? = nil)
        case tasting(ScanTastingHandoff, QuickRecordDraft)
        case recording(ScanTastingHandoff, QuickRecordDraft)
        case saved(ScanTastingHandoff, WineRecord)
        case recordDetail(ScanTastingHandoff, WineRecord)
    }

    private struct StoryReturn {
        let edition: WineStoryEdition
        let draft: QuickRecordDraft
    }

    private enum ManualEntryAction {
        case backToCandidates
        case confirm
    }

    let ownerID: UUID
    let identification: WineIdentificationService
    let loadStory: @Sendable (WineStoryLookup) async throws -> WineStoryEdition?
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let loadRecordAwards: @Sendable (WineRecord) async throws -> [AchievementBadge]
    let authentication: AuthenticationSession
    let saveRecord: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadBottlePhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let loadRecordDetail: @Sendable (UUID, UUID) async throws -> WineRecordDetail
    let loadSavedStory: @Sendable (WineRecord) async throws -> SavedWineStory?
    let onAccountSwitch: (UUID) -> Void
    let onRecordSaved: () -> Void
    let onShowMap: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: ScanMode = .bottle
    @State private var phase: Phase = .capturing
    @State private var manualFields: ManualScanWineFields?
    @State private var vintageDrafts: [UUID: CandidateVintageDraft] = [:]
    @State private var hasSwitchedAccount = false
    @State private var showsAchievements = false
    @State private var storyAchievement = StoryAchievement()
    @FocusState private var focusedManualField: ManualEntryField?
    @State private var pendingManualAction: ManualEntryAction?

    var body: some View {
        currentPage
            .sheet(isPresented: $showsAchievements) {
                AchievementSheet(
                    resolveOwnerID: { try await authentication.currentOwner()?.id },
                    loadAchievements: loadAchievements,
                    records: .init(
                        detail: loadRecordDetail, photo: loadBottlePhoto,
                        catalogPhoto: loadCatalogPhoto, story: loadSavedStory,
                        completeStory: completeStory, achievements: loadAchievements, discover: discover
                    )
                )
            }
    }

    @ViewBuilder
    private var currentPage: some View {
        switch phase {
        case .capturing:
            ScanScreen(ownerID: ownerID, mode: $mode) { photo in
                manualFields = nil
                vintageDrafts.removeAll()
                storyAchievement = StoryAchievement()
                phase = .reviewing(photo)
            }
        case .reviewing(let photo):
            ScanPhotoReview(photo: photo) {
                phase = .identifying(photo)
            } retake: {
                phase = .capturing
            }
        case .identifying(let photo):
            WineScanLoadingView(phase: .identifying)
                .safeAreaInset(edge: .top) {
                    navigationBar(
                        back: { phase = .reviewing(photo) },
                        backLabel: "写真の確認に戻る",
                        backID: "scan.backToPhotoReview",
                        isLoading: true
                    )
                }
                .task(id: photo.id) { await identify(photo) }
        case .choosing(let photo, let fallback):
            page("ワインの候補", id: "scan.candidates") {
                Text("写真のラベルと見比べて、合うワインを選んでください。")
                    .foregroundStyle(Brand.mutedInk)
                bottleImage(photo)
                ForEach(fallback.candidates) { candidate in
                    let suggestedVintage = fallback.vintageForConfirmation(from: candidate)
                    Button {
                        if let suggestedVintage {
                            if vintageDrafts[candidate.id] == nil {
                                vintageDrafts[candidate.id] = CandidateVintageDraft(suggestedVintage: suggestedVintage)
                            }
                            phase = .confirmingVintage(photo, fallback, candidate)
                        } else {
                            phase = .story(photo, .catalog(candidate))
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                ScanWineDetails(wine: .catalog(candidate), titleStyle: .headline)
                                if case .year(let year) = suggestedVintage {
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
        case .confirmingVintage(let photo, let fallback, let candidate):
            page("収穫年を確認", id: "scan.confirmVintage", back: { phase = .choosing(photo, fallback) }) {
                Text("ラベルに書かれている年を選んでください。")
                    .foregroundStyle(Brand.mutedInk)
                bottleImage(photo)
                ScanWineDetails(wine: .catalog(candidate), titleStyle: .title2, showsAttributes: false)
                CandidateVintageForm(
                    draft: Binding(
                        get: { vintageDrafts[candidate.id] ?? CandidateVintageDraft() },
                        set: { vintageDrafts[candidate.id] = $0 }
                    )
                ) { vintage in
                    phase = .story(photo, fallback.confirm(vintage, for: candidate))
                }
            }
        case .entering(let photo, let fallback):
            let backToCandidates: (() -> Void)? = fallback.candidates.isEmpty ? nil : {
                finishManualEditing(with: .backToCandidates)
            }
            page("ワインの名前を入力", id: "scan.manualEntry", back: backToCandidates) {
                switch fallback.reason {
                case .uncertain where fallback.candidates.isEmpty:
                    Text("一致するワインが見つかりませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                case .unreadable:
                    Text("ラベルの文字を読み取れませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                case .unavailable:
                    Text("ワインを照合できませんでした。写真を見ながら入力できます。")
                        .foregroundStyle(Brand.mutedInk)
                case .uncertain:
                    EmptyView()
                }
                bottleImage(photo)
                if let fields = manualFields {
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
        case .story(let photo, let wine, let resume):
            ScanStoryReader(
                photo: photo, wine: wine, loadStory: loadStory, resumeEdition: resume?.edition,
                achievement: storyAchievement, completeStory: completeStory,
                onShowAchievements: { showsAchievements = true },
                navigationBar: { navigationBar(isLoading: $0) }
            ) { handoff in
                phase = .tasting(handoff, resume?.draft ?? QuickRecordDraft(authentication: authentication))
            }
            .background(Brand.burgundy.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
        case .tasting(let handoff, let draft):
            let backToStory: (() -> Void)? = handoff.edition.map { edition in
                { phase = .story(handoff.photo, handoff.wine, resume: StoryReturn(edition: edition, draft: draft)) }
            }
            page("飲んでみる", id: "scan.tasting", back: backToStory,
                 backLabel: "ストーリーに戻る", backID: "scan.backToStory") {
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
                onOwnerAuthorized: { authorizedOwnerID in
                    if authorizedOwnerID != ownerID, !hasSwitchedAccount {
                        hasSwitchedAccount = true
                        onAccountSwitch(authorizedOwnerID)
                    }
                },
                onSaved: { record in
                    storyAchievement.reassignAfterSave(
                        ownerID: record.ownerID, storyID: record.storyID, using: completeStory
                    )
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
                    loadAwards: loadRecordAwards,
                    loadPhoto: loadBottlePhoto,
                    loadCatalogPhoto: loadCatalogPhoto,
                    storyAchievement: storyAchievement,
                    retryStoryRead: { storyAchievement.retry(using: completeStory) },
                    onShowAchievements: { showsAchievements = true },
                    onShowRecord: { phase = .recordDetail(handoff, record) },
                    onShowMap: onShowMap
                )
            }
            .environment(\.colorScheme, .dark)
        case .recordDetail(let handoff, let record):
            RecordDetailView(
                recordID: record.id,
                ownerID: record.ownerID,
                scanPhoto: handoff.photo,
                loadDetail: loadRecordDetail,
                loadStory: loadSavedStory,
                completeStory: completeStory,
                loadAchievements: loadAchievements,
                loadPhoto: loadBottlePhoto,
                loadCatalogPhoto: loadCatalogPhoto,
                discover: discover
            )
            .safeAreaInset(edge: .top) {
                navigationBar(
                    back: { phase = .saved(handoff, record) },
                    backLabel: "保存結果に戻る",
                    backID: "record.backToDiscovery"
                )
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private func navigationBar(
        back: (() -> Void)? = nil,
        backLabel: LocalizedStringKey = "候補に戻る",
        backID: String = "scan.backToCandidates",
        isLoading: Bool = false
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
        .foregroundStyle(isLoading ? Brand.ivory : Brand.primaryInk)
        .background(isLoading ? Brand.burgundy : Brand.canvas)
    }

    private func page<Content: View>(
        _ title: LocalizedStringKey,
        id: String,
        back: (() -> Void)? = nil,
        backLabel: LocalizedStringKey = "候補に戻る",
        backID: String = "scan.backToCandidates",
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
        .safeAreaInset(edge: .top) { navigationBar(back: back, backLabel: backLabel, backID: backID) }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.canvas.ignoresSafeArea())
    }

    private func bottleImage(_ photo: ScanPhoto) -> some View {
        ScannedBottleImage(photo: photo)
            .frame(maxWidth: .infinity)
            .frame(height: 124)
    }

    private func openManualEntry(_ photo: ScanPhoto, _ fallback: WineIdentificationFallback) {
        if manualFields == nil {
            manualFields = ManualScanWineFields(fallback.manualDraft)
        }
        phase = .entering(photo, fallback)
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
        guard case .entering(let photo, let fallback) = phase else { return }
        switch action {
        case .backToCandidates:
            phase = .choosing(photo, fallback)
        case .confirm:
            guard let wine = manualFields?.validatedWine else { return }
            phase = .story(photo, .manual(wine))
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
    var showsAttributes = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(wine.producer)
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            Text(wine.wineName)
                .font(Brand.heading(titleStyle))
                .foregroundStyle(Brand.primaryInk)
            if showsAttributes {
                HStack {
                    if let region = wine.region { Text(region) }
                    switch wine.vintage {
                    case .year(let year):
                        Text("\(year, format: .number.grouping(.never))年")
                    case .nonVintage:
                        Text("ラベルに年の表記なし")
                    case .unknown:
                        EmptyView()
                    }
                }
                .font(.footnote)
                .foregroundStyle(Brand.mutedInk)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CandidateVintageForm: View {
    @Binding var draft: CandidateVintageDraft
    let confirm: (WineVintage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let confirmedYear = draft.confirmedYear
            if draft.otherYear != nil {
                TextField("収穫年", text: Binding(get: { draft.otherYear ?? "" }, set: { draft.otherYear = $0 }))
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("scan.otherVintageField")
                VintageYearRangeHint()
                Button("ホイールで年を選ぶ") { draft.otherYear = nil }
                    .buttonStyle(.glass)
            } else {
                Picker("収穫年", selection: $draft.selection) {
                    ForEach(CandidateVintageDraft.wheelYears.reversed(), id: \.self) { year in
                        Text("\(year, format: .number.grouping(.never))年").tag(year)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 126)
                .accessibilityIdentifier("scan.vintageWheel")
                Button("別の年を入力") { draft.otherYear = "" }
                    .buttonStyle(.glass)
            }

            Button {
                if let confirmedYear { confirm(.year(confirmedYear)) }
            } label: {
                Group {
                    if let confirmedYear {
                        Text("\(confirmedYear, format: .number.grouping(.never))年で続ける")
                    } else {
                        Text("この年で続ける")
                    }
                }
                .foregroundStyle(Brand.burgundy)
            }
            .buttonStyle(.glassProminent)
            .tint(Brand.gold)
            .disabled(confirmedYear == nil)
            .accessibilityIdentifier("scan.confirmYear")

            Button("年が分からないまま進む") { confirm(.unknown) }
                .buttonStyle(.glass)
                .accessibilityIdentifier("scan.unknownVintage")
            Button("ラベルに年の表記がない") { confirm(.nonVintage) }
                .buttonStyle(.glass)
                .accessibilityIdentifier("scan.confirmNonVintage")
        }
    }
}

private struct VintageYearRangeHint: View {
    var body: some View {
        let years = WineVintage.acceptedYears
        Text("\(years.lowerBound, format: .number.grouping(.never))〜\(years.upperBound, format: .number.grouping(.never))年を入力してください。")
            .font(.footnote)
            .foregroundStyle(Brand.mutedInk)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                if !fields.vintage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   WineVintage.parseEnteredYear(fields.vintage) == nil {
                    VintageYearRangeHint()
                }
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
