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
    let loadStory: @Sendable (WineRecord) async throws -> WineStoryEdition?
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery

    @State private var state: LoadState = .loading
    @State private var request = 0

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
                    if let scanPhoto {
                        ScannedBottleImage(photo: scanPhoto)
                            .frame(maxWidth: .infinity)
                            .frame(height: 248)
                    } else {
                        SavedBottlePhoto(path: detail.record.photoPath, ownerID: ownerID, loadPhoto: loadPhoto)
                    }
                    metadata(for: detail)
                    tasting(detail.record)
                    SavedStorySection(record: detail.record, loadStory: loadStory, opensStory: opensStory)
                    DetailConnectionSection(record: detail.record, discover: discover, loadPhoto: loadPhoto)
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
        .background(Brand.canvas.ignoresSafeArea())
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
                LabeledContent("収穫年", value: "収穫年の指定なし")
            }
            let places = [detail.countryName, detail.regionName].compactMap { $0 }
            if !places.isEmpty {
                LabeledContent("産地", value: places.joined(separator: " ・ "))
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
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
    let ownerID: UUID
    let loadPhoto: @Sendable (String, UUID) async throws -> Data

    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempts = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("ボトルの写真")
                    .accessibilityIdentifier("record.photo")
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
            failed = false
            do {
                let bytes = try await loadPhoto(path, ownerID)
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
    let record: WineRecord
    let loadStory: @Sendable (WineRecord) async throws -> WineStoryEdition?
    let opensStory: Bool

    @State private var story: WineStoryEdition?
    @State private var loading = true
    @State private var failed = false
    @State private var replay = false
    @State private var openedAutomatically = false
    @State private var attempts = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("この1本のストーリー")
                .font(Brand.heading(.title3))
                .accessibilityAddTraits(.isHeader)
            if let story {
                StoryDiscoveries(edition: story)
                Button("ストーリーを読み返す") { replay = true }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("record.reread")
            } else if loading, record.storyID != nil {
                ProgressView("ストーリーを読み込んでいます")
            } else if failed {
                Button("ストーリーを再読み込み") { attempts += 1 }
                    .buttonStyle(.glass)
            } else {
                Text("この記録に保存されたストーリーはありません。")
                    .foregroundStyle(Brand.mutedInk)
            }
        }
        .task(id: attempts) {
            loading = true
            failed = false
            do {
                let edition = try await loadStory(record)
                try Task.checkCancellation()
                story = edition
                loading = false
                if opensStory, edition != nil, !openedAutomatically {
                    openedAutomatically = true
                    replay = true
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                loading = false
            }
        }
        .fullScreenCover(isPresented: $replay) {
            if let story {
                SavedStoryReplay(edition: story) { replay = false }
            }
        }
    }
}

private struct SavedStoryReplay: View {
    let edition: WineStoryEdition
    let onClose: () -> Void

    @State private var isShowingSummary = false

    var body: some View {
        Group {
            if isShowingSummary {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("この1本の発見")
                            .font(Brand.heading(.title))
                            .accessibilityAddTraits(.isHeader)
                        StoryDiscoveries(edition: edition)
                        Button("記録に戻る", action: onClose)
                            .buttonStyle(.glass)
                    }
                    .frame(maxWidth: 520, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
            } else {
                StoryPager(edition: edition, startAt: .grape, onBack: onClose) {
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
        .background(Brand.canvas.ignoresSafeArea())
    }
}

private struct DetailConnectionSection: View {
    let record: WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadPhoto: @Sendable (String, UUID) async throws -> Data

    @State private var connection: WineRecordDiscovery.Connection?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let connection {
                Text("過去の1本とのつながり")
                    .font(Brand.heading(.title3))
                    .accessibilityAddTraits(.isHeader)
                SavedWineConnectionCard(connection: connection, ownerID: record.ownerID, loadPhoto: loadPhoto)
            }
        }
        .task(id: record.id) {
            let result = try? await discover(record)
            guard !Task.isCancelled else { return }
            connection = result?.connection
        }
    }
}
