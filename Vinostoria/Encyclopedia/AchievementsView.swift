import SwiftUI

struct AchievementBadge: Identifiable, Equatable, Sendable {
    enum Tier: String, Decodable, Sendable {
        case standard, advanced, special

        fileprivate var label: LocalizedStringKey {
            switch self {
            case .standard: "通常"
            case .advanced: "上級"
            case .special: "特別"
            }
        }
    }

    let number: Int
    let name: String
    let requirement: String
    let tier: Tier
    let earned: Bool

    var id: Int { number }

    fileprivate var status: LocalizedStringKey {
        earned ? "獲得済み" : "未獲得"
    }
}

struct AchievementsView: View {
    private enum Category: CaseIterable {
        case encounters, regions, grapes, stories, countries

        var title: LocalizedStringKey {
            switch self {
            case .encounters: "ワインとの出会い"
            case .regions: "産地の探索"
            case .grapes: "ぶどう品種の発見"
            case .stories: "物語と記憶"
            case .countries: "国別実績"
            }
        }

        var numbers: ClosedRange<Int> {
            switch self {
            case .encounters: 1...5
            case .regions: 6...10
            case .grapes: 11...14
            case .stories: 15...18
            case .countries: 19...26
            }
        }
    }

    let badges: [AchievementBadge]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedBadge: AchievementBadge?

    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.adaptive(minimum: 155), spacing: 8, alignment: .top)]
        }
        return Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                progress

                ForEach(Category.allCases, id: \.self) { category in
                    let entries = badges.filter { category.numbers.contains($0.number) }
                        .sorted { $0.number < $1.number }
                    if !entries.isEmpty {
                        Section {
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(entries) { badge in
                                    Button {
                                        selectedBadge = badge
                                    } label: {
                                        badgeTile(badge)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("achievements.badge.\(badge.number)")
                                }
                            }
                        } header: {
                            Text(category.title)
                                .font(Brand.heading(.headline))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .navigationTitle("実績バッジ")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedBadge) { badge in
            AchievementBadgeDetail(badge: badge)
        }
    }

    private var progress: some View {
        let earned = badges.count(where: \.earned)
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(earned) / \(badges.count) 獲得")
                .font(.headline)
                .accessibilityLabel("全\(badges.count)個のうち\(earned)個を獲得")
                .accessibilityIdentifier("achievements.progress")

            if earned == 0 {
                Text("ワインを記録したり、ストーリーを読んだりすると、バッジを獲得できます。")
                    .font(.subheadline)
                    .foregroundStyle(Brand.mutedInk)
            }
        }
    }

    private func badgeTile(_ badge: AchievementBadge) -> some View {
        VStack(spacing: 3) {
            AchievementBadgeArtwork(badge: badge)
                .frame(width: 80, height: 80)

            Text(badge.name)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Text(badge.status)
                .font(.caption)
                .foregroundStyle(badge.earned ? Brand.accentInk : Brand.mutedInk)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .background(badge.earned ? Brand.cardSurface : Brand.canvas, in: .rect(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(Brand.rule)
        }
        .contentShape(.rect(cornerRadius: 13))
        .accessibilityElement(children: .combine)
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
                            let glows = !reduceMotion && glowing.contains(badge.number)
                            AchievementBadgeArtwork(badge: badge)
                                .frame(width: 42, height: 42)
                                .shadow(color: glows ? Brand.gold : .clear, radius: 6)
                                .shadow(color: glows ? Brand.gold.opacity(0.65) : .clear, radius: 2)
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
            .task(id: orderedBadges.map(\.number)) {
                let new = revealHistory.consume(orderedBadges.map(\.number))
                guard !reduceMotion, !new.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.18)) { glowing.formUnion(new) }
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(.easeIn(duration: 0.48)) { glowing.subtract(new) }
            }
        }
    }

    private var heading: some View {
        Text("\(orderedBadges.count)つのバッジを獲得")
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

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(badge.status)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(badge.earned ? Brand.accentInk : Brand.mutedInk)
                    Spacer()
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("閉じる")
                    .accessibilityIdentifier("achievements.detail.close")
                }

                AchievementBadgeArtwork(badge: badge)
                    .frame(width: 160, height: 160)

                Text(badge.name)
                    .font(Brand.heading(.title2))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(badge.tier.label)
                    .font(.caption)
                    .foregroundStyle(Brand.mutedInk)

                VStack(alignment: .leading, spacing: 4) {
                    Text("取得条件")
                        .font(.caption)
                        .foregroundStyle(Brand.mutedInk)
                    Text(badge.requirement)
                        .font(.subheadline)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: 520)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Brand.primaryInk)
        .presentationBackground(Brand.canvas)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .accessibilityIdentifier("achievements.detail")
    }
}

private struct AchievementBadgeArtwork: View {
    let badge: AchievementBadge

    var body: some View {
        Image("AchievementBadge\(badge.number)")
            .resizable()
            .scaledToFit()
            .saturation(badge.earned ? 1 : 0)
            .opacity(badge.earned ? 1 : 0.5)
            .accessibilityHidden(true)
    }
}
