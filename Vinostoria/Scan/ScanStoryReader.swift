import SwiftUI

struct ScanStoryReader: View {
    private enum Cover {
        case loading
        case published(WineStoryEdition)
        case unavailable
        case failed
    }

    private enum Stage {
        case cover(Cover)
        case reading(WineStoryEdition, startAt: StoryTheme)
        case summary(WineStoryEdition)
    }

    let photo: ScanPhoto
    let wine: ScannedWineIdentity
    let achievement: StoryAchievement
    let loadStory: @Sendable (WineStoryLookup) async throws -> WineStoryEdition?
    let completeStory: @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge]
    let onShowAchievements: () -> Void
    let onTaste: (ScanTastingHandoff) -> Void

    @State private var stage: Stage
    @State private var loadAttempt = 0

    init(
        photo: ScanPhoto,
        wine: ScannedWineIdentity,
        loadStory: @escaping @Sendable (WineStoryLookup) async throws -> WineStoryEdition?,
        resumeEdition: WineStoryEdition? = nil,
        achievement: StoryAchievement,
        completeStory: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge],
        onShowAchievements: @escaping () -> Void,
        onTaste: @escaping (ScanTastingHandoff) -> Void
    ) {
        self.photo = photo
        self.wine = wine
        self.loadStory = loadStory
        self.achievement = achievement
        self.completeStory = completeStory
        self.onShowAchievements = onShowAchievements
        self.onTaste = onTaste
        _stage = State(initialValue: resumeEdition.map { .reading($0, startAt: .glass) } ?? .cover(.loading))
    }

    var body: some View {
        Group {
            switch stage {
            case .cover(let cover):
                scrollPage { coverPage(cover) }
            case .reading(let edition, let startAt):
                StoryPager(edition: edition, startAt: startAt) {
                    stage = .cover(.published(edition))
                } onReadAll: {
                    achievement.complete(
                        StoryReadRequest(ownerID: photo.ownerID, storyID: edition.id, vintage: wine.vintage),
                        using: completeStory
                    )
                } onFinish: {
                    stage = .summary(edition)
                }
            case .summary(let edition):
                scrollPage { summaryPage(edition) }
            }
        }
        .foregroundStyle(Brand.primaryInk)
        .task(id: loadAttempt) { await load() }
    }

    @ViewBuilder
    private func coverPage(_ cover: Cover) -> some View {
        Text("この1本の物語")
            .font(Brand.heading(.title))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("scan.storyCover")
        ScannedBottleImage(photo: photo)
            .frame(maxWidth: .infinity)
            .frame(height: 280)
        ScanWineDetails(wine: wine, titleStyle: .title2)

        switch cover {
        case .loading:
            ProgressView("ストーリーを読み込んでいます")
        case .published(let edition):
            if !edition.discoveries.isEmpty {
                Text("この1本の発見は\(edition.discoveries.count)つ")
                    .foregroundStyle(Brand.mutedInk)
            }
            StoryAction("ストーリーを読む", id: "story.read") {
                stage = .reading(edition, startAt: .grape)
            }
        case .unavailable:
            Text("このワインのストーリーはまだありません。")
                .foregroundStyle(Brand.mutedInk)
                .accessibilityIdentifier("story.unavailable")
            tasteAction(edition: nil)
        case .failed:
            Text("ストーリーを読み込めませんでした。")
                .foregroundStyle(Brand.mutedInk)
            Button("もう一度読み込む") {
                stage = .cover(.loading)
                loadAttempt += 1
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            tasteAction(edition: nil)
        }
    }

    @ViewBuilder
    private func summaryPage(_ edition: WineStoryEdition) -> some View {
        Text(
            edition.discoveries.isEmpty
                ? "ストーリーを読み終えました"
                : "この1本の発見は\(edition.discoveries.count)つ"
        )
            .font(Brand.heading(.title))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("story.summary")
        StoryAchievementNotice(
            achievement: achievement, complete: completeStory, onShowAchievements: onShowAchievements
        )
        StoryDiscoveries(edition: edition)
        tasteAction(edition: edition)
        Button("カードに戻る") {
            stage = .reading(edition, startAt: .glass)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    private func tasteAction(edition: WineStoryEdition?) -> some View {
        StoryAction("飲んでみる", id: "story.taste") {
            onTaste(ScanTastingHandoff(photo: photo, wine: wine, edition: edition))
        }
    }

    private func scrollPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
        }
    }

    private func load() async {
        guard case .cover(.loading) = stage else { return }
        guard case let .catalog(cuveeID, wineID, _) = wine.recordIdentity else {
            stage = .cover(.unavailable)
            return
        }
        do {
            let edition = try await loadStory(
                WineStoryLookup(cuveeID: cuveeID, wineID: wineID, ownerID: photo.ownerID)
            )
            guard !Task.isCancelled else { return }
            stage = .cover(edition.map(Cover.published) ?? .unavailable)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            stage = .cover(.failed)
        }
    }
}

struct StoryDiscoveries: View {
    let edition: WineStoryEdition

    var body: some View {
        ForEach(edition.discoveries) { discovery in
            VStack(alignment: .leading, spacing: 6) {
                Text("発見 \(discovery.id)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.accentInk)
                Text(discovery.text)
                    .font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Brand.cardSurface, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("story.discovery.\(discovery.id)")
        }
    }
}

struct StoryPager: View {
    let edition: WineStoryEdition
    let onBack: () -> Void
    let onReadAll: () -> Void
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleTheme: StoryTheme?
    @State private var visitedThemes: Set<StoryTheme> = []

    init(
        edition: WineStoryEdition, startAt: StoryTheme,
        onBack: @escaping () -> Void, onReadAll: @escaping () -> Void, onFinish: @escaping () -> Void
    ) {
        self.edition = edition
        self.onBack = onBack
        self.onReadAll = onReadAll
        self.onFinish = onFinish
        _visibleTheme = State(initialValue: startAt)
    }

    private var activeTheme: StoryTheme { visibleTheme ?? .grape }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                let pageWidth = min(520, max(1, geometry.size.width - 48))
                let margin = (geometry.size.width - pageWidth) / 2
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(edition.cards, id: \.theme) { card in
                            ScrollView {
                                StoryCard(
                                    topic: topic(for: card),
                                    explanation: card.body,
                                    plainWording: card.plainWording,
                                    landRegion: edition.landRegion,
                                    source: card.source.label,
                                    sourceURL: card.source.linkURL
                                )
                                .padding(.vertical, 8)
                            }
                            .frame(width: pageWidth, height: geometry.size.height)
                            .accessibilityHidden(card.theme != activeTheme)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                .scrollPosition(id: $visibleTheme, anchor: .leading)
                .onScrollTargetVisibilityChange(idType: StoryTheme.self, threshold: 0.65) { themes in
                    let previousCount = visitedThemes.count
                    visitedThemes.formUnion(themes)
                    if previousCount < StoryTheme.allCases.count && visitedThemes.count == StoryTheme.allCases.count {
                        onReadAll()
                    }
                }
                .accessibilityIdentifier("story.pager")
            }

            HStack {
                Button("戻る") {
                    if let previous = StoryTheme.allCases.first(where: { $0.number == activeTheme.number - 1 }) {
                        move(to: previous)
                    } else {
                        onBack()
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("story.previous")
                Spacer()
                StoryAction(activeTheme == .glass ? "まとめへ" : "次のカード", id: "story.next") {
                    if let next = StoryTheme.allCases.first(where: { $0.number == activeTheme.number + 1 }) {
                        move(to: next)
                    } else {
                        onFinish()
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
    }

    private func move(to theme: StoryTheme) {
        withAnimation(reduceMotion ? nil : .easeInOut) {
            visibleTheme = theme
        }
    }

    private func topic(for card: WineStoryEdition.Card) -> StoryCard.Topic {
        let discovery = card.discovery.flatMap { point in
            StoryCard.Discovery(rawValue: point.id).map { number in
                StoryCard.DiscoveryPoint(number: number, text: point.text)
            }
        }
        switch card.theme {
        case .grape: return .grape(discovery: discovery)
        case .land: return .land(discovery: discovery)
        case .maker: return .maker(discovery: discovery)
        case .glass: return .glass(tastingFocus: card.tastingFocus ?? "")
        }
    }
}

private struct StoryAction: View {
    let title: LocalizedStringKey
    let id: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) {
        self.title = title
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(Brand.burgundy)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Brand.gold)
        .accessibilityIdentifier(id)
    }
}
