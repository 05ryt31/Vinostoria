import Observation
import Supabase
import SwiftUI

struct StoryReadRequest: Sendable {
    let ownerID: UUID
    let storyID: UUID
    let vintage: WineVintage
    let requestID = UUID()
}

struct AchievementClient: Sendable {
    private struct Definition: Decodable {
        let displayOrder: Int
        let nameJa: String
        let descriptionJa: String
        let tier: AchievementBadge.Tier
        let geographyCountryCode: String?
        let geographyNameJa: String?
        let geographyRegionSlug: String?
        let userBadges: [Award]?

        struct Award: Decodable {
            let earnedAt: Date
            let recordID: UUID?

            enum CodingKeys: String, CodingKey {
                case earnedAt = "earned_at"
                case recordID = "earned_record_id"
            }
        }

        enum CodingKeys: String, CodingKey {
            case displayOrder = "display_order"
            case nameJa = "name_ja"
            case descriptionJa = "description_ja"
            case tier
            case geographyCountryCode = "geography_country_code"
            case geographyNameJa = "geography_name_ja"
            case geographyRegionSlug = "geography_region_slug"
            case userBadges = "user_badges"
        }

        func badge(earned: Bool) -> AchievementBadge {
            let geography: AchievementBadge.Geography?
            if let geographyCountryCode, let geographyNameJa {
                geography = .init(countryCode: geographyCountryCode, name: geographyNameJa, regionSlug: geographyRegionSlug)
            } else {
                geography = nil
            }
            let award = userBadges?.first
            return AchievementBadge(
                number: displayOrder, name: nameJa, requirement: descriptionJa, tier: tier, earned: earned,
                geography: geography, earnedAt: award?.earnedAt, recordID: award?.recordID
            )
        }
    }

    private struct RecordAward: Decodable {
        let badge: Definition
    }

    private struct StoryParameters: Encodable {
        let p_story_id: UUID
        let p_vintage_key: Int
        let p_request_id: UUID
    }

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend
    private let definitionFields = "*"

    func collection(ownerID: UUID?) async throws -> [AchievementBadge] {
        let client = try await client(ownerID: ownerID)
        let fields = ownerID == nil ? definitionFields : definitionFields + ",user_badges(earned_at,earned_record_id)"
        let rows: [Definition] = try await client.from("badge_definitions")
            .select(fields)
            .not("display_order", operator: .is, value: "null")
            .order("display_order")
            .execute().value
        if let ownerID { try await validate(ownerID) }
        return rows.map { $0.badge(earned: $0.userBadges?.isEmpty == false) }
    }

    func awards(for record: WineRecord) async throws -> [AchievementBadge] {
        let client = try await client(ownerID: record.ownerID)
        let rows: [RecordAward] = try await client.from("user_badges")
            .select("badge:badge_definitions!inner(\(definitionFields))")
            .eq("user_id", value: record.ownerID)
            .eq("earned_record_id", value: record.id)
            .execute().value
        try await validate(record.ownerID)
        return rows.map { $0.badge.badge(earned: true) }.sorted { $0.number < $1.number }
    }

    func complete(_ read: StoryReadRequest) async throws -> [AchievementBadge] {
        let client = try await client(ownerID: read.ownerID)
        let key: Int
        switch read.vintage {
        case .unknown: key = -1
        case .nonVintage: key = 0
        case .year(let year): key = year
        }
        let rows: [Definition] = try await client.rpc("complete_wine_story", params: StoryParameters(
            p_story_id: read.storyID, p_vintage_key: key, p_request_id: read.requestID
        )).execute().value
        try await validate(read.ownerID)
        return rows.map { $0.badge(earned: true) }
    }

    private func client(ownerID: UUID?) async throws -> PostgrestClient {
        var headers = ["apikey": configuration.publishableKey]
        if let ownerID {
            headers["Authorization"] = "Bearer \(try await authentication.accessToken(for: ownerID))"
        }
        try Task.checkCancellation()
        return PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"), headers: headers, retryEnabled: false
        )
    }

    private func validate(_ ownerID: UUID) async throws {
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
    }
}

struct AchievementCollection: View {
    private enum LoadState {
        case loading
        case loaded(ownerID: UUID?, badges: [AchievementBadge])
        case failed
    }

    let readRevision: Int
    let resolveOwnerID: () async throws -> UUID?
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    var records: AchievementRecordAccess? = nil

    @State private var attempt = 0
    @State private var loadedRevision: Int?
    @State private var state: LoadState = .loading

    var body: some View {
        Group {
            switch loadedRevision == readRevision ? state : .loading {
            case .loading:
                ProgressView("実績を読み込んでいます")
            case .loaded(let ownerID, let badges):
                AchievementsView(badges: badges, ownerID: ownerID, records: records)
            case .failed:
                ContentUnavailableView {
                    Label("実績を読み込めませんでした", systemImage: "medal")
                } actions: {
                    Button("もう一度読み込む") { attempt += 1 }
                        .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Brand.ivory)
        .background(Brand.burgundy, ignoresSafeAreaEdges: .all)
        .navigationTitle("")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task(id: [readRevision, attempt]) { [readRevision] in
            state = .loading
            do {
                let ownerID = try await resolveOwnerID()
                let badges = try await loadAchievements(ownerID)
                try Task.checkCancellation()
                state = .loaded(ownerID: ownerID, badges: badges)
                loadedRevision = readRevision
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
                loadedRevision = readRevision
            }
        }
    }
}

struct AchievementSheet: View {
    let resolveOwnerID: () async throws -> UUID?
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    var records: AchievementRecordAccess? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AchievementCollection(
                readRevision: 0, resolveOwnerID: resolveOwnerID, loadAchievements: loadAchievements, records: records
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                        .accessibilityIdentifier("achievements.close")
                }
            }
        }
    }
}

@MainActor
@Observable
final class StoryAchievement {
    private enum State {
        case idle
        case submitting
        case awarded([AchievementBadge])
        case failed
    }

    let badgeReveals = BadgeRevealHistory()
    private var state: State = .idle
    private var request: StoryReadRequest?

    var badges: [AchievementBadge] {
        if case .awarded(let badges) = state { return badges }
        return []
    }

    var canRetry: Bool {
        if case .failed = state { return true }
        return false
    }

    func complete(
        _ request: StoryReadRequest,
        using submit: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    ) {
        guard self.request == nil else { return }
        self.request = request
        send(request, using: submit)
    }

    func reassignAfterSave(
        ownerID: UUID, storyID: UUID?,
        using submit: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    ) {
        guard let read = request, read.ownerID != ownerID, read.storyID == storyID else { return }
        let reassigned = StoryReadRequest(ownerID: ownerID, storyID: read.storyID, vintage: read.vintage)
        request = reassigned
        send(reassigned, using: submit)
    }

    func retry(using submit: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]) {
        guard case .failed = state, let request else { return }
        send(request, using: submit)
    }

    private func send(
        _ request: StoryReadRequest,
        using submit: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    ) {
        state = .submitting
        Task {
            let result: State
            do {
                result = .awarded(try await submit(request))
            } catch AuthenticationFailure.ownerChanged {
                result = .awarded([])
            } catch {
                result = .failed
            }
            guard self.request?.requestID == request.requestID else { return }
            state = result
        }
    }
}

struct StoryAchievementNotice: View {
    let achievement: StoryAchievement
    let complete: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    var onShowAchievements: (() -> Void)?

    var body: some View {
        if !achievement.badges.isEmpty {
            EarnedBadgeNotice(
                badges: achievement.badges, revealHistory: achievement.badgeReveals,
                onShowAchievements: onShowAchievements
            )
        } else if achievement.canRetry {
            Button("読了の記録を再試行") { achievement.retry(using: complete) }
                .buttonStyle(.glass)
        }
    }
}
