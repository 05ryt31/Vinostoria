import SwiftUI

enum AppTab: String, Hashable {
    case home
    case worldMap
    case encyclopedia
    case myPage

    var title: LocalizedStringKey {
        switch self {
        case .home: "ホーム"
        case .worldMap: "世界地図"
        case .encyclopedia: "図鑑"
        case .myPage: "マイページ"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .worldMap: "globe"
        case .encyclopedia: "book"
        case .myPage: "person.circle"
        }
    }
}

struct AppShell: View {
    private enum ScanRoute {
        case idle
        case confirmingAge
        case dismissingAgeConfirmation
        case opening
        case ready(AuthOwner)
        case failed(AuthenticationFailure)
    }

    private enum OwnerObservation: Equatable {
        case unresolved
        case resolved(UUID?)
    }

    let services: AppServices
    @Environment(\.colorScheme) private var systemColorScheme
    private var authentication: AuthenticationSession { services.authentication }
    @AppStorage("vinostoria.minimumAgeConfirmed") private var hasConfirmedAge = false
    @AppStorage("vinostoria.onboardingCompleted") private var onboardingCompleted = false
    @State private var selection: AppTab = .home
    @State private var scanRoute: ScanRoute = .idle
    @State private var ownerObservation: OwnerObservation = .unresolved
    @State private var readRevision = 0

    var body: some View {
        Group {
            if onboardingCompleted {
                tabContent
            } else {
                OnboardingView {
                    onboardingCompleted = true
                    beginScan()
                } showHome: {
                    onboardingCompleted = true
                }
            }
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .overlay {
            if case .opening = scanRoute {
                ProgressView("スキャンを準備しています")
                    .padding(16)
                    .background(Brand.canvas, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(isPresented: showsAgeConfirmation, onDismiss: {
            if case .dismissingAgeConfirmation = scanRoute { openScan() }
        }) {
            ageConfirmationSheet
        }
        .fullScreenCover(item: scanOwner) { owner in
            BottleScanFlow(
                ownerID: owner.id,
                identification: services.identification,
                loadStory: services.loadStory,
                completeStory: completeStory,
                loadAchievements: services.loadAchievements,
                loadRecordAwards: services.loadRecordAwards,
                authentication: services.authentication,
                saveRecord: services.saveRecord,
                discover: services.discover,
                loadBottlePhoto: services.loadBottlePhoto,
                loadCatalogPhoto: services.loadCatalogPhoto,
                loadRecordDetail: services.loadRecordDetail,
                loadSavedStory: services.loadSavedStory,
                onAccountSwitch: { observeOwner($0) },
                onRecordSaved: { readRevision += 1 },
                onShowMap: {
                    selection = .worldMap
                    scanRoute = .idle
                }
            )
        }
        .alert("スキャンを始められませんでした", isPresented: showsScanFailure) {
            Button("再試行") { beginScan() }
            Button("閉じる", role: .cancel) { scanRoute = .idle }
        } message: {
            if case .failed(let failure) = scanRoute { Text(failure.message) }
        }
    }

    private var tabContent: some View {
        TabView(selection: $selection) {
            Tab(value: .home) {
                HomeDashboard(
                    readRevision: readRevision,
                    resolveOwner: { try await resolveOwner() },
                    loadRecords: services.loadCollection,
                    loadFilters: services.loadCollectionFilters,
                    loadPhoto: services.loadBottlePhoto,
                    loadCatalogPhoto: services.loadCatalogPhoto,
                    startScan: beginScan,
                    openMap: { selection = .worldMap },
                    detail: recordDetail
                )
                .toolbarVisibility(.hidden, for: .tabBar)
            }
            Tab(value: .worldMap) {
                WorldMapView(
                    readRevision: readRevision,
                    resolveOwner: { try await resolveOwner() },
                    progress: services.loadMapProgress,
                    records: services.loadMapRecords,
                    loadPhoto: services.loadBottlePhoto,
                    loadCatalogPhoto: services.loadCatalogPhoto
                ) { summary in
                    recordDetail(recordID: summary.id, ownerID: summary.record.ownerID, opensStory: false)
                }
            }
            Tab(value: .encyclopedia) {
                EncyclopediaScreen(
                    readRevision: readRevision,
                    resolveOwner: resolveOwner,
                    loadGrapeDiscoveries: services.loadGrapeDiscoveries,
                    loadWineTerms: services.loadWineTerms,
                    loadAchievements: services.loadAchievements,
                    achievementRecords: .init(
                        detail: services.loadRecordDetail, photo: services.loadBottlePhoto,
                        catalogPhoto: services.loadCatalogPhoto, story: services.loadSavedStory,
                        completeStory: completeStory, achievements: services.loadAchievements, discover: services.discover
                    )
                )
            }
            Tab(value: .myPage) {
                MyPageScreen(
                    authentication: authentication,
                    scanOwnerID: scanOwner.wrappedValue?.id,
                    observedOwnerID: observedOwnerID,
                    readRevision: readRevision,
                    loadProfile: services.loadAccountProfile,
                    saveDisplayName: services.saveAccountDisplayName,
                    deleteAccount: services.deleteAccount,
                    hasConfirmedAge: hasConfirmedAge,
                    resolveOwner: resolveOwner,
                    onOwnerResolved: observeOwner
                )
                .background(Brand.canvas, ignoresSafeAreaEdges: .all)
                .toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.tabBarOnly)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBar(selection: $selection) {
                beginScan()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .environment(\.colorScheme, .dark)
    }

    private var showsAgeConfirmation: Binding<Bool> {
        Binding(
            get: {
                if case .confirmingAge = scanRoute { return true }
                return false
            },
            set: {
                if !$0, case .confirmingAge = scanRoute { scanRoute = .idle }
            }
        )
    }

    private var ageConfirmationSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("ワインをスキャンする前に、20歳以上であることを確認してください。")
                        .foregroundStyle(Brand.primaryInk)
                    Text("20歳未満の方はご利用いただけません。")
                        .font(.subheadline)
                        .foregroundStyle(Brand.mutedInk)
                    Button {
                        hasConfirmedAge = true
                        scanRoute = .dismissingAgeConfirmation
                    } label: {
                        Text("20歳以上です")
                            .foregroundStyle(Brand.burgundy)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Brand.gold)
                    .controlSize(.large)
                    .accessibilityIdentifier("ageConfirmation.confirm")
                }
                .padding(24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Brand.canvas, ignoresSafeAreaEdges: .all)
            .navigationTitle("年齢確認")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { scanRoute = .idle }
                        .accessibilityIdentifier("ageConfirmation.cancel")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var scanOwner: Binding<AuthOwner?> {
        Binding(
            get: {
                if case .ready(let owner) = scanRoute { return owner }
                return nil
            },
            set: { if $0 == nil { scanRoute = .idle } }
        )
    }

    private var showsScanFailure: Binding<Bool> {
        Binding(
            get: {
                if case .failed = scanRoute { return true }
                return false
            },
            set: {
                if !$0, case .failed = scanRoute { scanRoute = .idle }
            }
        )
    }

    private func beginScan() {
        switch scanRoute {
        case .idle, .failed:
            break
        case .confirmingAge, .dismissingAgeConfirmation, .opening, .ready:
            return
        }

        guard hasConfirmedAge else {
            scanRoute = .confirmingAge
            return
        }
        openScan()
    }

    private func openScan() {
        scanRoute = .opening
        Task {
            do {
                let owner = try await authentication.ownerForScan()
                observeOwner(owner.id)
                scanRoute = .ready(owner)
            } catch {
                scanRoute = .failed(error as? AuthenticationFailure ?? .serviceUnavailable)
            }
        }
    }

    private func resolveOwner() async throws -> AuthOwner? {
        let revision = readRevision
        let owner = try await authentication.currentOwner()
        try Task.checkCancellation()
        if readRevision == revision { observeOwner(owner?.id) }
        return owner
    }

    private var observedOwnerID: UUID? {
        if case .resolved(let id) = ownerObservation { return id }
        return nil
    }

    private func observeOwner(_ id: UUID?) {
        let resolved = OwnerObservation.resolved(id)
        if ownerObservation != .unresolved, ownerObservation != resolved { readRevision += 1 }
        ownerObservation = resolved
    }

    private func completeStory(_ request: StoryReadRequest) async throws -> [AchievementBadge] {
        let awards = try await services.completeStory(request)
        if !awards.isEmpty { readRevision += 1 }
        return awards
    }

    private func recordDetail(recordID: UUID, ownerID: UUID, opensStory: Bool) -> some View {
        RecordDetailView(
            recordID: recordID,
            ownerID: ownerID,
            opensStory: opensStory,
            loadDetail: services.loadRecordDetail,
            loadStory: services.loadSavedStory,
            completeStory: completeStory,
            loadAchievements: services.loadAchievements,
            loadPhoto: services.loadBottlePhoto,
            loadCatalogPhoto: services.loadCatalogPhoto,
            discover: services.discover
        )
        .environment(\.colorScheme, systemColorScheme)
    }
}

#Preview("ホーム") {
    AppShell(services: .configured())
}
