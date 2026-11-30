import Observation
import SwiftUI

struct BottleScanFlow: View {
    private enum Phase {
        case capturing
        case reviewing(ScanPhoto)
        case identifying(ScanPhoto)
        case choosing(ScanPhoto, WineIdentificationFallback)
        case entering(ScanPhoto, WineIdentificationFallback, route: ManualEntryRoute, fields: ManualScanWineFields)
        case story(ScanPhoto, ScannedWineIdentity)
    }

    private enum ManualEntryRoute: Hashable {
        case unmatched
        case differentVintage(UUID)
    }

    let ownerID: UUID
    let identification: WineIdentificationService

    @Environment(\.dismiss) private var dismiss
    @State private var mode: ScanMode = .bottle
    @State private var phase: Phase = .capturing
    @State private var manualFields: [ManualEntryRoute: ManualScanWineFields] = [:]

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
                    let suggestedDraft = fallback.draftForDifferentVintage(from: candidate)
                    Button {
                        if let suggestedDraft {
                            openManualEntry(photo, fallback, route: .differentVintage(candidate.id), prefill: suggestedDraft)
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
        case .entering(let photo, let fallback, let route, let fields):
            let backToCandidates: (() -> Void)? = fallback.candidates.isEmpty ? nil : {
                phase = .choosing(photo, fallback)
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
                case (.uncertain, .differentVintage):
                    Text("ラベルから読み取った年と、候補の年が異なります。写真を見ながら確認してください。")
                        .foregroundStyle(Brand.mutedInk)
                case (.uncertain, .unmatched):
                    EmptyView()
                }
                bottleImage(photo)
                ManualScanWineForm(
                    fields: fields,
                    nameHints: fallback.reading?.nameHints ?? []
                ) { wine in
                    phase = .story(photo, .manual(wine))
                }
            }
        case .story(let photo, let wine):
            page("この1本の物語", id: "scan.storyCover") {
                ScannedBottleImage(photo: photo)
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                ScanWineDetails(wine: wine, titleStyle: .title2)
            }
        }
    }

    private func navigationBar(backToCandidates: (() -> Void)? = nil) -> some View {
        HStack {
            if let backToCandidates {
                Button(action: backToCandidates) {
                    Image(systemName: "chevron.backward")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("候補に戻る")
                .accessibilityIdentifier("scan.backToCandidates")
                Spacer()
            }
            ScanCloseButton { dismiss() }
            if backToCandidates == nil { Spacer() }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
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
        .safeAreaInset(edge: .top) { navigationBar(backToCandidates: backToCandidates) }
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
        let fields = manualFields[route] ?? ManualScanWineFields(prefill ?? fallback.manualDraft)
        manualFields[route] = fields
        phase = .entering(photo, fallback, route: route, fields: fields)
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

private enum ScannedWineIdentity {
    case catalog(WineCatalogMatch)
    case manual(ManualScanWine)

    var label: (wineName: String, producer: String, vintage: Int?, region: String?) {
        switch self {
        case .catalog(let match):
            (match.wineName, match.producer, match.vintage, match.region)
        case .manual(let wine):
            (wine.wineName, wine.producer, wine.vintage, nil)
        }
    }
}

private struct ScanWineDetails: View {
    let wine: ScannedWineIdentity
    let titleStyle: Font.TextStyle

    var body: some View {
        let details = wine.label
        VStack(alignment: .leading, spacing: 6) {
            Text(details.producer)
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            Text(details.wineName)
                .font(Brand.heading(titleStyle))
                .foregroundStyle(Brand.primaryInk)
            HStack {
                if let region = details.region { Text(region) }
                if let year = details.vintage { Text("\(year, format: .number.grouping(.never))年") }
            }
            .font(.footnote)
            .foregroundStyle(Brand.mutedInk)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ManualScanWine: Equatable {
    let wineName: String
    let producer: String
    let vintage: Int?

    init?(wineName: String, producer: String, vintageText: String) {
        let name = wineName.trimmingCharacters(in: .whitespacesAndNewlines)
        let maker = producer.trimmingCharacters(in: .whitespacesAndNewlines)
        let year = vintageText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty, !maker.isEmpty else { return nil }
        let vintage = Int(year.precomposedStringWithCompatibilityMapping)
        guard year.isEmpty || vintage.map({ (1...9999).contains($0) }) == true else { return nil }
        self.wineName = name
        self.producer = maker
        self.vintage = vintage
    }
}

@MainActor
@Observable
private final class ManualScanWineFields {
    var wineName: String
    var producer: String
    var vintage: String

    init(_ draft: ManualScanWineDraft) {
        wineName = draft.wineName
        producer = draft.producer
        vintage = draft.vintage.map(String.init) ?? ""
    }
}

private struct ManualScanWineForm: View {
    @Bindable var fields: ManualScanWineFields
    let nameHints: [String]
    let confirm: (ManualScanWine) -> Void

    var body: some View {
        let wine = ManualScanWine(wineName: fields.wineName, producer: fields.producer, vintageText: fields.vintage)
        VStack(spacing: 12) {
            field("ワイン名", text: $fields.wineName, id: "scan.wineName")
            field("生産者", text: $fields.producer, id: "scan.producer")
            field("収穫年（任意）", text: $fields.vintage, id: "scan.vintage")
                .keyboardType(.numberPad)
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
            Button {
                if let wine { confirm(wine) }
            } label: {
                Text("このワインで続ける")
                    .foregroundStyle(Brand.burgundy)
            }
            .buttonStyle(.glassProminent)
            .tint(Brand.gold)
            .disabled(wine == nil)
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
