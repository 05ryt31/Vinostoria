import SwiftUI

struct AchievementBadge: Identifiable, Equatable, Sendable {
    enum Tier: String, Decodable, Sendable {
        case standard, advanced, special

        var label: String {
            switch self {
            case .standard: "通常"
            case .advanced: "上級"
            case .special: "特別"
            }
        }
    }

    struct Geography: Equatable, Sendable {
        let countryCode: String
        let name: String
        let regionSlug: String?
    }

    let number: Int
    let name: String
    let requirement: String
    let tier: Tier
    let earned: Bool
    var geography: Geography? = nil
    var earnedAt: Date? = nil
    var recordID: UUID? = nil

    var id: Int { number }
    var gridName: String { geography?.name ?? name }
    var isCountry: Bool { geography != nil && !isRegion }
    var isRegion: Bool { geography?.regionSlug != nil }
    var status: LocalizedStringKey { earned ? "取得済み" : "未取得" }
}

struct AchievementRecordAccess: Sendable {
    let detail: @Sendable (UUID, UUID) async throws -> WineRecordDetail
    let photo: @Sendable (String, UUID) async throws -> Data
    let catalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let story: @Sendable (WineRecord) async throws -> SavedWineStory?
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let achievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery

    @MainActor
    func recordDetail(for record: WineRecord) -> RecordDetailView {
        RecordDetailView(
            recordID: record.id, ownerID: record.ownerID, loadDetail: detail, loadStory: story,
            completeStory: completeStory, loadAchievements: achievements, loadPhoto: photo,
            loadCatalogPhoto: catalogPhoto, discover: discover
        )
    }
}

struct AchievementsView: View {
    private enum Filter: String, CaseIterable {
        case all = "すべて"
        case core = "基本"
        case countries = "国別"
        case regions = "地方別"
    }

    private let coreSections: [(LocalizedStringKey, ClosedRange<Int>)] = [
        ("ワインとの出会い", 1...5), ("産地の探索", 6...10),
        ("ぶどう品種の発見", 11...14), ("物語と記憶", 15...18)
    ]

    let badges: [AchievementBadge]
    var ownerID: UUID? = nil
    var records: AchievementRecordAccess? = nil

    @State private var filter: Filter = .all

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                progress
                filters
                if filter == .all || filter == .core {
                    heading("基本実績")
                    ForEach(coreSections.indices, id: \.self) { index in
                        let (title, range) = coreSections[index]
                        let entries = badges.filter { range.contains($0.number) }
                        if !entries.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Brand.gold)
                                    .accessibilityAddTraits(.isHeader)
                                AchievementBadgeGrid(badges: entries)
                            }
                        }
                    }
                }
                if filter == .all || filter == .countries {
                    section("国別実績", badges.filter(\.isCountry))
                }
                if filter == .all || filter == .regions {
                    section("地方別実績", badges.filter(\.isRegion))
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.ivory)
        .background(Brand.burgundy.ignoresSafeArea())
        .navigationDestination(for: AchievementBadge.ID.self) { number in
            if let badge = badges.first(where: { $0.id == number }) {
                AchievementBadgeDetail(
                    badge: badge,
                    regions: badge.geography.map { country in
                        badges.filter { $0.isRegion && $0.geography?.countryCode == country.countryCode }
                    } ?? [],
                    ownerID: ownerID,
                    records: records
                )
            }
        }
    }

    private var progress: some View {
        let earned = badges.count(where: \.earned)
        return VStack(alignment: .leading, spacing: 9) {
            Text("実績")
                .font(Brand.heading(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            Text("ワインと歩んだ、あなたの物語。")
                .font(.subheadline)
                .foregroundStyle(Brand.ivory.opacity(0.75))
            HStack(alignment: .firstTextBaseline) {
                Text("\(earned) / \(badges.count)")
                    .font(.title2.monospacedDigit())
                Spacer()
                Text("取得済み")
                    .font(.caption)
                    .foregroundStyle(Brand.ivory.opacity(0.75))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("全\(badges.count)個のうち\(earned)個を取得済み")
            .accessibilityIdentifier("achievements.progress")
            ProgressView(value: Double(earned), total: Double(max(1, badges.count)))
                .tint(Brand.gold)
                .accessibilityHidden(true)
        }
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { filterButtons(expand: true) }
            ScrollView(.horizontal) {
                HStack(spacing: 4) { filterButtons(expand: false) }
            }
            .scrollIndicators(.hidden)
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .accessibilityLabel("実績カテゴリ")
    }

    private func filterButtons(expand: Bool) -> some View {
        ForEach(Filter.allCases, id: \.self) { option in
            Button {
                filter = option
            } label: {
                Text(option.rawValue)
                    .font(.subheadline.weight(.medium))
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(minWidth: 64, maxWidth: expand ? .infinity : nil, minHeight: 44)
                    .foregroundStyle(filter == option ? Brand.gold : Brand.ivory)
                    .background {
                        if filter == option {
                            Capsule().fill(Brand.gold.opacity(0.19))
                        }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(filter == option ? .isSelected : [])
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Brand.heading(.title3))
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ entries: [AchievementBadge]) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(title)
                AchievementBadgeGrid(badges: entries)
            }
        }
    }
}

private struct AchievementBadgeGrid: View {
    let badges: [AchievementBadge]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        let normal = GridItem(.flexible(), spacing: 8, alignment: .top)
        return dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.adaptive(minimum: 155), spacing: 8, alignment: .top)]
            : Array(repeating: normal, count: 3)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(badges.sorted { $0.number < $1.number }) { badge in
                NavigationLink(value: badge.id) {
                    VStack(spacing: 4) {
                        AchievementBadgeArtwork(badge: badge)
                            .frame(width: 72, height: 72)
                        Text(badge.gridName)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(badge.status)
                            .font(.caption2)
                            .foregroundStyle(badge.earned ? Brand.gold : Brand.ivory.opacity(0.65))
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 131)
                    .background(Brand.achievementSurface, in: .rect(cornerRadius: 13))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13)
                            .strokeBorder(Brand.gold.opacity(badge.earned ? 0.28 : 0.15))
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("achievements.badge.\(badge.number)")
            }
        }
    }
}

@MainActor
final class BadgeRevealHistory {
    private var revealed: Set<Int> = []

    func consume(_ numbers: [Int]) -> Set<Int> {
        let new = Set(numbers).subtracting(revealed)
        revealed.formUnion(new)
        return new
    }
}

struct EarnedBadgeNotice: View {
    let badges: [AchievementBadge]
    let revealHistory: BadgeRevealHistory
    var allowsReveal = true
    var onShowAchievements: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glowing: Set<Int> = []

    private var orderedBadges: [AchievementBadge] {
        var numbers: Set<Int> = []
        return badges.sorted { $0.number < $1.number }.filter { numbers.insert($0.number).inserted }
    }

    var body: some View {
        if !badges.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        heading
                        Spacer(minLength: 8)
                        action
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        heading
                        action
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 180 : 130), spacing: 8)]) {
                    ForEach(orderedBadges) { badge in
                        HStack(spacing: 6) {
                            AchievementBadgeArtwork(badge: badge, glowing: !reduceMotion && glowing.contains(badge.number))
                                .frame(width: 42, height: 42)
                            Text(badge.name)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Brand.primaryInk)
            .background(Brand.cardSurface, in: .rect(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(Brand.rule)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("achievements.notice")
            .task(id: allowsReveal ? orderedBadges.map(\.number) : []) {
                guard allowsReveal else { return }
                let new = revealHistory.consume(orderedBadges.map(\.number))
                guard !reduceMotion, !new.isEmpty else { return }
                await pulseBadgeGlow { isGlowing in
                    if isGlowing {
                        glowing.formUnion(new)
                    } else {
                        glowing.subtract(new)
                    }
                }
            }
        }
    }

    private var heading: some View {
        Text("\(orderedBadges.count)つの実績を取得")
            .font(Brand.heading(.headline))
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var action: some View {
        if let onShowAchievements {
            Button("実績を見る", action: onShowAchievements)
                .buttonStyle(.glass)
                .accessibilityIdentifier("achievements.notice.open")
        }
    }
}

private struct AchievementBadgeDetail: View {
    let badge: AchievementBadge
    let regions: [AchievementBadge]
    let ownerID: UUID?
    let records: AchievementRecordAccess?

    @State private var linkedRecord: WineRecordDetail?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if badge.isCountry, let geography = badge.geography {
                    Text(geography.name)
                        .font(Brand.heading(.largeTitle))
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(spacing: 10) {
                    AchievementBadgeArtwork(badge: badge)
                        .frame(width: badge.isCountry ? 152 : 198, height: badge.isCountry ? 152 : 198)
                    Text(badge.name)
                        .font(Brand.heading(.title2))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(badge.tier.label)実績")
                        .font(.caption)
                        .foregroundStyle(Brand.gold)
                    Text(badge.requirement)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        stateLabel
                        Spacer(minLength: 12)
                        stateDescription
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        stateLabel
                        stateDescription
                    }
                }
                if badge.isCountry && !regions.isEmpty {
                    Text("この国の産地")
                        .font(Brand.heading(.title3))
                        .accessibilityAddTraits(.isHeader)
                    AchievementBadgeGrid(badges: regions)
                }
                if let linkedRecord, let records {
                    Text("この実績につながった一本")
                        .font(Brand.heading(.headline))
                        .accessibilityAddTraits(.isHeader)
                    NavigationLink {
                        records.recordDetail(for: linkedRecord.record)
                    } label: {
                        SavedBottleRecordRow(
                            record: linkedRecord, loadPhoto: records.photo, loadCatalogPhoto: records.catalogPhoto
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("achievements.detail.record")
                }
            }
            .frame(maxWidth: 520)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.ivory)
        .background(Brand.burgundy.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .accessibilityIdentifier("achievements.detail")
        .task(id: badge.recordID) {
            linkedRecord = nil
            guard let recordID = badge.recordID, let ownerID, let records,
                  let record = try? await records.detail(recordID, ownerID), !Task.isCancelled else { return }
            linkedRecord = record
        }
    }

    private var stateLabel: some View {
        Text(badge.status)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(badge.earned ? Brand.gold : Brand.ivory.opacity(0.70))
    }

    @ViewBuilder
    private var stateDescription: some View {
        if let date = badge.earnedAt {
            Text(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "ja_JP"))))
                .font(.subheadline)
                .foregroundStyle(Brand.ivory.opacity(0.78))
                .accessibilityIdentifier("achievements.detail.earnedAt")
        } else if !badge.earned {
            Text("まだ出会っていない物語")
                .font(.subheadline)
                .foregroundStyle(Brand.ivory.opacity(0.78))
        }
    }
}

struct AchievementCelebration: View {
    let badges: [AchievementBadge]
    let showCollection: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var appeared = false
    @State private var glowing = false

    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize || badges.count == 1 {
            return [GridItem(.flexible())]
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("新しい実績を取得しました")
                    .font(Brand.heading(.title2))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(badges) { badge in
                        VStack(spacing: 8) {
                            AchievementBadgeArtwork(badge: badge, glowing: !reduceMotion && glowing)
                                .frame(width: 112, height: 112)
                                .scaleEffect(appeared || reduceMotion ? 1 : 0.9)
                                .opacity(appeared || reduceMotion ? 1 : 0.4)
                            Text(badge.name)
                                .font(.subheadline.weight(.semibold))
                            Text(badge.requirement)
                                .font(.footnote)
                                .foregroundStyle(Brand.ivory.opacity(0.75))
                        }
                        .multilineTextAlignment(.center)
                        .accessibilityElement(children: .combine)
                    }
                }
                Button {
                    showCollection()
                    dismiss()
                } label: {
                    Text("コレクションを見る")
                        .foregroundStyle(Brand.burgundy)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .tint(Brand.gold)
                .accessibilityIdentifier("achievements.celebration.open")
                Button {
                    dismiss()
                } label: {
                    Text("閉じる")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("achievements.celebration.close")
            }
            .frame(maxWidth: 520)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.ivory)
        .presentationBackground(Brand.achievementSurface)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize || badges.count > 2
            ? [.large] : [.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
        .task {
            guard !reduceMotion, !appeared else { return }
            withAnimation(.easeOut(duration: 0.24)) { appeared = true }
            await pulseBadgeGlow { glowing = $0 }
        }
        .accessibilityIdentifier("achievements.celebration")
    }
}

@MainActor
private func pulseBadgeGlow(_ setGlowing: (Bool) -> Void) async {
    withAnimation(.easeOut(duration: 0.18)) { setGlowing(true) }
    try? await Task.sleep(for: .milliseconds(260))
    withAnimation(.easeIn(duration: 0.48)) { setGlowing(false) }
}

private struct AchievementBadgeArtwork: View {
    let badge: AchievementBadge
    var glowing = false

    var body: some View {
        Image("AchievementBadge\(badge.number)")
            .resizable()
            .scaledToFit()
            .saturation(badge.earned ? 1 : 0)
            .opacity(badge.earned ? 1 : 0.60)
            .shadow(color: glowing ? Brand.gold : .clear, radius: 6)
            .shadow(color: glowing ? Brand.gold.opacity(0.65) : .clear, radius: 2)
            .accessibilityHidden(true)
    }
}
