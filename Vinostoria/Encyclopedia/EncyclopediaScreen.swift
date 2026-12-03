import SwiftUI

struct EncyclopediaScreen: View {
    private enum Route: Hashable { case achievements }

    let readRevision: Int
    let resolveOwner: () async throws -> AuthOwner?
    let loadGrapeDiscoveries: @Sendable (UUID) async throws -> Set<String>
    let loadWineTerms: @Sendable () async throws -> [WineTerm]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let achievementRecords: AchievementRecordAccess

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("図鑑")
                        .font(Brand.heading(.largeTitle))
                        .foregroundStyle(Brand.primaryInk)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.encyclopedia")

                    destinationLink("ぶどう品種図鑑", id: "encyclopedia.grapeGuide") {
                        GrapeGuide(
                            readRevision: readRevision,
                            resolveOwner: resolveOwner,
                            loadDiscoveries: loadGrapeDiscoveries
                        )
                    }
                    destinationLink("ワイン用語", id: "encyclopedia.wineTerms") {
                        WineTermsGuide(load: loadWineTerms)
                    }
                    NavigationLink(value: Route.achievements) {
                        destinationRow("実績バッジ")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("encyclopedia.achievements")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(Brand.canvas, ignoresSafeAreaEdges: .all)
            .navigationTitle("図鑑")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .achievements:
                    AchievementCollection(
                        readRevision: readRevision,
                        resolveOwnerID: { try await resolveOwner()?.id },
                        loadAchievements: loadAchievements,
                        records: achievementRecords
                    )
                }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .toolbarVisibility(.hidden, for: .tabBar)
    }

    private func destinationLink<Destination: View>(
        _ title: LocalizedStringKey, id: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            destinationRow(title)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func destinationRow(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer(minLength: 12)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.mutedInk)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.primaryInk)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: 44)
        .paperCard(cornerRadius: 16)
    }
}

private struct WineTermsGuide: View {
    private enum LoadState {
        case loading
        case loaded([WineTerm])
        case failed
    }

    let load: @Sendable () async throws -> [WineTerm]
    @State private var state: LoadState = .loading
    @State private var attempt = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                switch state {
                case .loading:
                    ProgressView("用語を読み込んでいます")
                case .loaded(let terms) where terms.isEmpty:
                    Text("表示できる用語はまだありません。")
                        .foregroundStyle(Brand.mutedInk)
                case .loaded(let terms):
                    ForEach(terms) { term in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(term.term)
                                .font(Brand.heading(.title3))
                                .foregroundStyle(Brand.primaryInk)
                                .accessibilityAddTraits(.isHeader)
                            Text(term.definition)
                                .font(.body)
                                .foregroundStyle(Brand.primaryInk)
                            if let source = term.source, let url = source.linkURL {
                                Link("出典　\(source.label)", destination: url)
                                    .font(.footnote)
                                    .tint(Brand.mutedInk)
                                    .accessibilityIdentifier("wineTerms.source.\(term.id)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .failed:
                    Text("用語を読み込めませんでした。")
                        .foregroundStyle(Brand.mutedInk)
                    Button("再試行") { attempt += 1 }
                        .buttonStyle(.glass)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .navigationTitle("ワイン用語")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task(id: attempt) {
            state = .loading
            do {
                let terms = try await load()
                try Task.checkCancellation()
                state = .loaded(terms)
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
            }
        }
    }
}
