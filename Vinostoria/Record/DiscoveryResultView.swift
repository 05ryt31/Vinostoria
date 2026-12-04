import SwiftUI
import UIKit

struct DiscoveryResultView: View {
    private enum LoadState {
        case loading
        case loaded(WineRecordDiscovery)
        case failed
    }

    let record: WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadAwards: @Sendable (WineRecord) async throws -> [AchievementBadge]
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let storyAchievement: StoryAchievement
    let retryStoryRead: () -> Void
    let onShowAchievements: () -> Void
    let onShowRecord: () -> Void
    let onShowMap: () -> Void

    @State private var state: LoadState = .loading
    @State private var attempts = 0
    @State private var awards: [AchievementBadge] = []
    @State private var awardLoadFailed = false
    @State private var awardAttempt = 0
    @State private var newAwards: [AchievementBadge] = []
    @State private var showsCelebration = false
    @State private var opensCollection = false

    private var earnedBadges: [AchievementBadge] {
        awards + storyAchievement.badges
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !earnedBadges.isEmpty {
                EarnedBadgeNotice(
                    badges: earnedBadges, revealHistory: storyAchievement.badgeReveals,
                    allowsReveal: !showsCelebration, onShowAchievements: onShowAchievements
                )
            }
            if awardLoadFailed {
                Button("取得した実績を再読み込み") { awardAttempt += 1 }
                    .buttonStyle(.glass)
            }
            if storyAchievement.canRetry {
                Button("読了の記録を再試行", action: retryStoryRead)
                    .buttonStyle(.glass)
            }
            switch state {
            case .loading:
                ProgressView("発見を確認しています")
            case .loaded(let discovery):
                if discovery.isFirstRecord {
                    Text("これが最初の1本です")
                        .font(Brand.heading(.title2))
                        .accessibilityIdentifier("discovery.firstRecord")
                } else if let connection = discovery.connection {
                    Text("過去の1本とのつながり")
                        .font(Brand.heading(.title3))
                        .accessibilityAddTraits(.isHeader)
                    SavedWineConnectionCard(
                        connection: connection, ownerID: record.ownerID, loadPhoto: loadPhoto,
                        loadCatalogPhoto: loadCatalogPhoto
                    )
                } else {
                    Text("つながりのある記録はまだありません。")
                        .foregroundStyle(Brand.mutedInk)
                }

                if discovery.newCountry != nil || discovery.newRegion != nil {
                    mapUpdate(country: discovery.newCountry, region: discovery.newRegion)
                }
            case .failed:
                Text("発見の内容を読み込めませんでした。")
                    .foregroundStyle(Brand.mutedInk)
                Button("もう一度読み込む") { attempts += 1 }
                    .buttonStyle(.glass)
            }

            Button {
                onShowRecord()
            } label: {
                Text("記録を見る")
                    .foregroundStyle(Brand.burgundy)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Brand.gold)
            .accessibilityIdentifier("discovery.record")
        }
        .task(id: awardAttempt) {
            awardLoadFailed = false
            do {
                let earned = try await loadAwards(record)
                try Task.checkCancellation()
                let revealed = storyAchievement.badgeReveals.consume(earned.map(\.id))
                awards = earned
                if !revealed.isEmpty {
                    newAwards = earned.filter { revealed.contains($0.id) }
                    showsCelebration = true
                }
            } catch {
                guard !Task.isCancelled else { return }
                awardLoadFailed = true
            }
        }
        .sheet(isPresented: $showsCelebration, onDismiss: {
            if opensCollection {
                opensCollection = false
                onShowAchievements()
            }
        }) {
            AchievementCelebration(badges: newAwards) { opensCollection = true }
        }
        .task(id: attempts) {
            state = .loading
            do {
                let discovery = try await discover(record)
                try Task.checkCancellation()
                state = .loaded(discovery)
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
            }
        }
    }

    private func mapUpdate(country: WineRecordDiscovery.Country?, region: WineRecordDiscovery.Region?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("地図が色づきました")
                .font(Brand.heading(.headline))
                .accessibilityAddTraits(.isHeader)
            if let country {
                Text(country.name)
                    .accessibilityIdentifier("discovery.newCountry")
            }
            if let region, region.name != country?.name {
                Text(region.name)
                    .accessibilityIdentifier("discovery.newRegion")
            }
            Button("世界地図を見る", systemImage: "globe", action: onShowMap)
                .buttonStyle(.glass)
                .accessibilityIdentifier("discovery.map")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard()
    }
}

struct SavedWineConnectionCard: View {
    let connection: WineRecordDiscovery.Connection
    let ownerID: UUID
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data

    @Environment(\.displayScale) private var displayScale
    @State private var cover: (connection: WineRecordDiscovery.Connection, image: Image, isCatalog: Bool)?

    var body: some View {
        ConnectionCard(
            photo: cover?.connection == connection ? cover?.image : nil,
            photoIsCatalog: cover?.connection == connection && cover?.isCatalog == true,
            previousBottle: previousBottle,
            connection: summary
        )
        .accessibilityIdentifier("discovery.connection")
        .task(id: connection) {
            let previous = connection
            guard cover?.connection != previous else { return }
            let longestSide = Int((82 * displayScale).rounded(.up))
            let thumbnail = await SavedBottleRecordRow.loadThumbnail(
                cuveeID: previous.cuveeID,
                longestSide: longestSide,
                loadCatalog: { try await loadCatalogPhoto($0, ownerID) },
                loadCaptured: { try await loadPhoto(previous.photoPath, ownerID) }
            )
            if let thumbnail, !Task.isCancelled {
                cover = (previous, Image(uiImage: UIImage(cgImage: thumbnail.image)), thumbnail.isCatalog)
            }
        }
    }

    private var previousBottle: String {
        let vintage = connection.harvestYear.map { "\($0)年" }
        return ([connection.producer, connection.wineName] + [vintage].compactMap { $0 }).joined(separator: " ")
    }

    private var summary: String {
        let shared: String
        switch connection.kind {
        case .sameCuvee:
            shared = "同じ銘柄です。"
        case .sameGrape:
            shared = connection.commonName.map { "共通のぶどうは\($0)です。" } ?? "同じぶどうを使っています。"
        case .sameRegion:
            shared = connection.commonName.map { "同じ\($0)のワインです。" } ?? "同じ産地のワインです。"
        }
        guard let difference = connection.difference else { return shared }
        switch difference.kind {
        case .vintage:
            return shared + "収穫年は前回が\(difference.previous)年、今回は\(difference.current)年です。"
        case .region:
            return shared + "産地は前回が\(difference.previous)、今回は\(difference.current)です。"
        }
    }
}
