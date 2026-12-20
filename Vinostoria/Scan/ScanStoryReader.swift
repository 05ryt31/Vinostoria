import SwiftUI

struct ScanStoryReader<NavigationBar: View>: View {
    private enum Cover {
        case published(WineStoryEdition)
        case unavailable
        case failed
    }

    private enum Stage {
        case loading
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
    let onContinue: (ScanTastingHandoff) -> Void
    let navigationBar: (Bool) -> NavigationBar

    @State private var stage: Stage
    @State private var loadAttempt = 0
    @State private var preview: UIImage?

    private var bottle: StoryBottle {
        StoryBottle(image: preview, producer: wine.producer, name: wine.wineName, region: wine.region, vintage: wine.vintage)
    }

    init(
        photo: ScanPhoto,
        wine: ScannedWineIdentity,
        loadStory: @escaping @Sendable (WineStoryLookup) async throws -> WineStoryEdition?,
        resumeEdition: WineStoryEdition? = nil,
        achievement: StoryAchievement,
        completeStory: @escaping @MainActor @Sendable (StoryReadRequest) async throws -> [AchievementBadge],
        onShowAchievements: @escaping () -> Void,
        @ViewBuilder navigationBar: @escaping (Bool) -> NavigationBar,
        onContinue: @escaping (ScanTastingHandoff) -> Void
    ) {
        self.photo = photo
        self.wine = wine
        self.loadStory = loadStory
        self.achievement = achievement
        self.completeStory = completeStory
        self.onShowAchievements = onShowAchievements
        self.onContinue = onContinue
        self.navigationBar = navigationBar
        let initialStage: Stage
        if let resumeEdition {
            initialStage = .summary(resumeEdition)
        } else if case .catalog = wine.recordIdentity {
            initialStage = .loading
        } else {
            initialStage = .cover(.unavailable)
        }
        _stage = State(initialValue: initialStage)
    }

    var body: some View {
        Group {
            switch stage {
            case .loading:
                WineScanLoadingView(phase: .story(wine))
            case .cover(let cover):
                scrollPage { coverPage(cover) }
            case .reading(let edition, let startAt):
                StoryPager(edition: edition, bottle: bottle, startAt: startAt, finishTitle: "飲んでみる") {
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
                StorySummary(edition: edition, bottle: bottle) {
                    StoryAchievementNotice(
                        achievement: achievement, complete: completeStory, onShowAchievements: onShowAchievements
                    )
                } actions: {
                    Button("戻る") { stage = .reading(edition, startAt: .glass) }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .accessibilityLabel("グラスに戻る")
                        .accessibilityIdentifier("scan.backToStory")
                    StoryAction("飲んだら記録する", id: "scan.beginRecord") {
                        onContinue(ScanTastingHandoff(photo: photo, wine: wine, edition: edition))
                    }
                }
            }
        }
        .foregroundStyle(Brand.primaryInk)
        .safeAreaInset(edge: .top) {
            if case .loading = stage {
                navigationBar(true)
            } else {
                navigationBar(false)
            }
        }
        .task(id: photo.id) {
            guard preview == nil, let image = UIImage(data: photo.jpegData) else { return }
            let prepared = await image.byPreparingForDisplay() ?? image
            if !Task.isCancelled { preview = prepared }
        }
        .task(id: loadAttempt) { await load() }
    }

    @ViewBuilder
    private func coverPage(_ cover: Cover) -> some View {
        Text("このワインのストーリー")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("scan.storyCover")
        VStack(spacing: 16) {
            bottle.cover
            if case .published(let edition) = cover {
                if let title = edition.discoveryTitle {
                    Text(title)
                        .font(Brand.heading(.title3))
                }
                Text("ぶどう、土地、造り手から、グラスで感じる味へ。")
                    .font(.footnote)
                    .foregroundStyle(Brand.mutedInk)
                StorySources(edition: edition)
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .paperCard(cornerRadius: 16)
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.gold) }

        switch cover {
        case .published(let edition):
            StoryAction("ストーリーを読む", id: "story.read") {
                stage = .reading(edition, startAt: .grape)
            }
        case .unavailable:
            Text("このワインのストーリーはまだありません。")
                .foregroundStyle(Brand.mutedInk)
                .accessibilityIdentifier("story.unavailable")
            tasteAction
        case .failed:
            Text("ストーリーを読み込めませんでした。")
                .foregroundStyle(Brand.mutedInk)
            Button("もう一度読み込む") {
                stage = .loading
                loadAttempt += 1
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityIdentifier("story.retry")
            tasteAction
        }
    }

    private var tasteAction: some View {
        StoryAction("飲んでみる", id: "story.taste") {
            onContinue(ScanTastingHandoff(photo: photo, wine: wine, edition: nil))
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
        guard case .loading = stage else { return }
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
    let bottle: StoryBottle
    let finishTitle: LocalizedStringKey
    let onBack: () -> Void
    let onReadAll: () -> Void
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleTheme: StoryTheme?
    @State private var visitedThemes: Set<StoryTheme> = []

    init(
        edition: WineStoryEdition, bottle: StoryBottle, startAt: StoryTheme, finishTitle: LocalizedStringKey,
        onBack: @escaping () -> Void, onReadAll: @escaping () -> Void, onFinish: @escaping () -> Void
    ) {
        self.edition = edition
        self.bottle = bottle
        self.finishTitle = finishTitle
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
                                bottle.header
                                    .padding(.bottom, 12)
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

            StoryControls {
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
                StoryAction(activeTheme == .glass ? finishTitle : "次のカード", id: "story.next") {
                    if let next = StoryTheme.allCases.first(where: { $0.number == activeTheme.number + 1 }) {
                        move(to: next)
                    } else {
                        onFinish()
                    }
                }
            }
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

struct WineScanLoadingView: View {
    enum Phase {
        case identifying
        case story(ScannedWineIdentity)

        var title: LocalizedStringKey {
            switch self {
            case .identifying: "ラベルを確認しています"
            case .story: "ワインの物語を読み込んでいます"
            }
        }

        var accessibilityID: String {
            switch self {
            case .identifying: "scan.identifying"
            case .story: "scan.storyLoading"
            }
        }
    }

    let phase: Phase
    @AccessibilityFocusState(for: .voiceOver) private var isHeadingFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    Image(.wineryLoading)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 196)
                        .accessibilityHidden(true)

                    VStack(spacing: 6) {
                        Text(phase.title)
                            .font(Brand.heading(.title2))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier(phase.accessibilityID)
                            .accessibilityFocused($isHeadingFocused)

                        detail
                            .font(.subheadline)
                            .foregroundStyle(Brand.ivory.opacity(0.85))
                    }

                    ProgressView()
                        .tint(Brand.gold)
                        .accessibilityHidden(true)

                    if case .story = phase {
                        Label("ワインを特定しました", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Brand.gold)
                    }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Brand.ivory)
                .padding(24)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .background(Brand.burgundy.ignoresSafeArea())
        .task(id: phase.accessibilityID) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            isHeadingFocused = true
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch phase {
        case .identifying:
            Text("ラベルの文字を読み取り、ワインの銘柄と照合しています。")
        case .story(let wine):
            if case .year(let year) = wine.vintage {
                Text("\(wine.producer) \(wine.wineName) \(year, format: .number.grouping(.never))年")
            } else {
                Text("\(wine.producer) \(wine.wineName)")
            }
        }
    }
}
