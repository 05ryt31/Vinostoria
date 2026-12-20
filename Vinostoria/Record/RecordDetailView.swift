import SwiftUI
import UIKit

struct RecordDetailView: View {
    private enum LoadState {
        case loading
        case loaded(WineRecordDetail)
        case failed
    }

    let recordID: UUID
    let ownerID: UUID
    var scanPhoto: ScanPhoto? = nil
    var opensStory = false
    let loadDetail: @Sendable (UUID, UUID) async throws -> WineRecordDetail
    let loadStory: @Sendable (WineRecord) async throws -> SavedWineStory?
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery

    @State private var state: LoadState = .loading
    @State private var request = 0
    @State private var bottleImage: UIImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("記録詳細")
                    .font(Brand.heading(.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("record.detail")

                switch state {
                case .loading:
                    ProgressView("記録を読み込んでいます")
                case .loaded(let detail):
                    SavedBottlePhoto(
                        path: detail.record.photoPath, scanPhoto: scanPhoto, ownerID: ownerID,
                        loadPhoto: loadPhoto, image: $bottleImage
                    )
                    metadata(for: detail)
                    tasting(detail.record)
                    SavedStorySection(
                        record: detail.record,
                        bottle: StoryBottle(
                            image: bottleImage, producer: detail.producer, name: detail.wineName, region: detail.regionName,
                            vintage: WineVintage(catalogYear: detail.record.harvestYear, isNonVintage: detail.record.isNonVintage),
                            grapes: detail.grapes
                        ),
                        loadStory: loadStory,
                        completeStory: completeStory,
                        loadAchievements: loadAchievements,
                        achievementRecords: .init(
                            detail: loadDetail, photo: loadPhoto, catalogPhoto: loadCatalogPhoto, story: loadStory,
                            completeStory: completeStory, achievements: loadAchievements, discover: discover
                        ),
                        opensStory: opensStory
                    )
                    DetailConnectionSection(
                        record: detail.record, discover: discover, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto
                    )
                case .failed:
                    Text("記録を読み込めませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                    Button("もう一度読み込む") { request += 1 }
                        .buttonStyle(.glass)
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.burgundy.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task(id: request) { await load() }
    }

    private func metadata(for detail: WineRecordDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(detail.producer)
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            Text(detail.wineName)
                .font(Brand.heading(.title2))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("record.detailName")
            if let harvestYear = detail.record.harvestYear {
                LabeledContent("収穫年") {
                    Text("\(harvestYear, format: .number.grouping(.never))年")
                }
            } else if detail.record.isNonVintage {
                LabeledContent("収穫年", value: "ラベルに年の表記なし")
            }
            if let origin = detail.originLabel {
                LabeledContent("産地", value: origin)
            }
            if !detail.grapes.isEmpty {
                LabeledContent("ぶどう", value: detail.grapes.joined(separator: " ・ "))
            }
            if let style = detail.style {
                LabeledContent("スタイル", value: style.label)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("スタイル")
                    .accessibilityValue(style.label)
                    .accessibilityIdentifier("record.style")
            }
        }
        .font(.subheadline)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard()
    }

    private func tasting(_ record: WineRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("自分の記録")
                .font(Brand.heading(.title3))
                .accessibilityAddTraits(.isHeader)
            HStack {
                Image(systemName: "star.fill")
                    .foregroundStyle(Brand.accentInk)
                    .accessibilityHidden(true)
                Text("\(record.stars) / 5")
                    .accessibilityLabel("自分の評価、5つ星中\(record.stars)つ")
            }
            .accessibilityIdentifier("record.storedRating")
            Text(displayDate(record.tastedOn))
                .font(.subheadline)
                .foregroundStyle(Brand.mutedInk)
            if let weight = record.bodyWeight {
                savedTaste("重さ", value: weight, lower: "軽い", upper: "重い")
            }
            if let mouthfeel = record.mouthfeel {
                savedTaste("口あたり", value: mouthfeel, lower: "すっきり", upper: "まろやか")
            }
            if let acidity = record.acidity {
                savedTaste("酸味", value: acidity, lower: "弱い", upper: "強い")
            }
            if let note = record.note {
                Text(note)
                    .font(.body)
                    .accessibilityIdentifier("record.storedNote")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard()
    }

    private func savedTaste(_ title: LocalizedStringKey, value: Double, lower: LocalizedStringKey, upper: LocalizedStringKey) -> some View {
        LabeledContent {
            SliderRow.reading(value: value, lowerLabel: lower, upperLabel: upper)
        } label: {
            Text(title)
        }
        .font(.subheadline)
    }

    private func displayDate(_ storedDay: String) -> String {
        let components = storedDay.split(separator: "-").compactMap { Int($0) }
        guard components.count == 3 else { return storedDay }
        return "\(components[0])年\(components[1])月\(components[2])日"
    }

    private func load() async {
        state = .loading
        do {
            let detail = try await loadDetail(recordID, ownerID)
            try Task.checkCancellation()
            state = .loaded(detail)
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}

private struct SavedBottlePhoto: View {
    let path: String
    let scanPhoto: ScanPhoto?
    let ownerID: UUID
    let loadPhoto: @Sendable (String, UUID) async throws -> Data

    @Binding var image: UIImage?
    @State private var failed = false
    @State private var attempts = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("ボトルの写真")
                    .accessibilityIdentifier(scanPhoto == nil ? "record.photo" : "scan.preview")
            } else if failed {
                VStack(spacing: 8) {
                    Text("写真を読み込めませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                    Button("写真を再読み込み") { attempts += 1 }
                        .buttonStyle(.glass)
                }
            } else {
                ProgressView("写真を読み込んでいます")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 248)
        .task(id: attempts) {
            guard image == nil else { return }
            failed = false
            do {
                let bytes: Data
                if let scanPhoto {
                    bytes = scanPhoto.jpegData
                } else {
                    bytes = try await loadPhoto(path, ownerID)
                }
                guard let decoded = UIImage(data: bytes) else {
                    if !Task.isCancelled { failed = true }
                    return
                }
                let prepared = await decoded.byPreparingForDisplay() ?? decoded
                try Task.checkCancellation()
                image = prepared
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private struct SavedStorySection: View {
    private enum LoadState {
        case loading
        case loaded(SavedWineStory?)
        case failed
    }

    let record: WineRecord
    let bottle: StoryBottle
    let loadStory: @Sendable (WineRecord) async throws -> SavedWineStory?
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let achievementRecords: AchievementRecordAccess
    let opensStory: Bool

    @State private var state: LoadState = .loading
    @State private var replay: WineStoryEdition?
    @State private var openedAutomatically = false
    @State private var attempts = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("この1本のストーリー")
                .font(Brand.heading(.title3))
                .accessibilityAddTraits(.isHeader)
            switch state {
            case .loaded(.original(let story)):
                StoryDiscoveries(edition: story)
                Button("ストーリーを読み返す") { replay = story }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("record.reread")
            case .loaded(.updated(let story)):
                Text("ストーリーの内容が更新されました。")
                    .foregroundStyle(Brand.mutedInk)
                Button("訂正版を読む") { replay = story }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("record.readCorrection")
            case .loaded(.withdrawn):
                Text("このストーリーは取り下げられました。")
                    .foregroundStyle(Brand.mutedInk)
            case .loading where record.storyID != nil:
                ProgressView("ストーリーを読み込んでいます")
            case .failed:
                Button("ストーリーを再読み込み") { attempts += 1 }
                    .buttonStyle(.glass)
            case .loading, .loaded(nil):
                Text("この記録に保存されたストーリーはありません。")
                    .foregroundStyle(Brand.mutedInk)
            }
        }
        .task(id: attempts) {
            state = .loading
            do {
                let savedStory = try await loadStory(record)
                try Task.checkCancellation()
                state = .loaded(savedStory)
                if opensStory, case .original(let story)? = savedStory, !openedAutomatically {
                    openedAutomatically = true
                    replay = story
                }
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
            }
        }
        .fullScreenCover(item: $replay) { story in
            SavedStoryReplay(
                edition: story, record: record, bottle: bottle, completeStory: completeStory,
                loadAchievements: loadAchievements, achievementRecords: achievementRecords
            ) { replay = nil }
        }
    }
}

private struct SavedStoryReplay: View {
    let edition: WineStoryEdition
    let record: WineRecord
    let bottle: StoryBottle
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let achievementRecords: AchievementRecordAccess
    let onClose: () -> Void

    @State private var isShowingSummary = false
    @State private var achievement = StoryAchievement()
    @State private var showsAchievements = false

    var body: some View {
        Group {
            if isShowingSummary {
                StorySummary(edition: edition, bottle: bottle) {
                    StoryAchievementNotice(
                        achievement: achievement, complete: completeStory,
                        onShowAchievements: { showsAchievements = true }
                    )
                } actions: {
                    StoryAction("記録に戻る", id: "record.endReplay", action: onClose)
                }
            } else {
                StoryPager(edition: edition, bottle: bottle, startAt: .grape, finishTitle: "まとめへ", onBack: onClose) {
                    achievement.complete(
                        StoryReadRequest(ownerID: record.ownerID, storyID: edition.id, vintage: bottle.vintage),
                        using: completeStory
                    )
                } onFinish: {
                    isShowingSummary = true
                }
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Spacer()
                ScanCloseButton(identifier: "record.closeReplay", action: onClose)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Brand.canvas)
        }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.burgundy.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showsAchievements) {
            AchievementSheet(
                resolveOwnerID: { record.ownerID }, loadAchievements: loadAchievements, records: achievementRecords
            )
        }
    }
}

private struct DetailConnectionSection: View {
    private enum LoadState {
        case loading
        case loaded(WineRecordDiscovery.Connection?)
        case failed
    }

    let record: WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data

    @State private var state: LoadState = .loading
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch state {
            case .loading, .loaded(nil):
                EmptyView()
            case .loaded(let connection?):
                Text("過去の1本とのつながり")
                    .font(Brand.heading(.title3))
                    .accessibilityAddTraits(.isHeader)
                SavedWineConnectionCard(
                    connection: connection, ownerID: record.ownerID, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto
                )
            case .failed:
                Text("過去の1本とのつながりを読み込めませんでした。")
                    .foregroundStyle(Brand.mutedInk)
                Button("もう一度読み込む") { attempt += 1 }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("record.connectionRetry")
            }
        }
        .task(id: attempt) {
            state = .loading
            do {
                let result = try await discover(record)
                guard !Task.isCancelled else { return }
                state = .loaded(result.connection)
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
            }
        }
    }
}
