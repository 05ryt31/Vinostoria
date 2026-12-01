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
        case opening
        case ready(AuthOwner)
        case failed(AuthenticationFailure)
    }

    let services: AppServices
    private var authentication: AuthenticationSession { services.authentication }
    @State private var selection: AppTab = .home
    @State private var scanRoute: ScanRoute = .idle
    @State private var readRevision = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab(value: .home) {
                HomeShell()
                    .background(Brand.canvas, ignoresSafeAreaEdges: .all)
                    .toolbarVisibility(.hidden, for: .tabBar)
            }
            Tab(value: .worldMap) {
                WorldMapView(
                    readRevision: readRevision,
                    resolveOwner: authentication.currentOwner,
                    progress: services.loadMapProgress,
                    records: services.loadMapRecords,
                    loadPhoto: services.loadBottlePhoto
                ) { summary in
                    RecordDetailView(
                        recordID: summary.id,
                        ownerID: summary.record.ownerID,
                        loadDetail: services.loadRecordDetail,
                        loadStory: services.loadSavedStory,
                        loadPhoto: services.loadBottlePhoto,
                        discover: services.discover
                    )
                }
            }
            Tab(value: .encyclopedia) {
                emptyTab(.encyclopedia, description: "ぶどうの品種やワイン用語を調べられる場所です。")
            }
            Tab(value: .myPage) {
                MyPageScreen(authentication: authentication, scanOwnerID: scanOwner.wrappedValue?.id)
                    .background(Brand.canvas, ignoresSafeAreaEdges: .all)
                    .toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.tabBarOnly)
        .onChange(of: selection) { previous, _ in
            if previous == .myPage { readRevision += 1 }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBar(selection: $selection) {
                beginScan()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .overlay {
            if case .opening = scanRoute {
                ProgressView("スキャンを準備しています")
                    .padding(16)
                    .background(Brand.canvas, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .fullScreenCover(item: scanOwner) { owner in
            BottleScanFlow(
                ownerID: owner.id,
                identification: services.identification,
                loadStory: services.loadStory,
                authentication: services.authentication,
                saveRecord: services.saveRecord,
                discover: services.discover,
                loadBottlePhoto: services.loadBottlePhoto,
                loadRecordDetail: services.loadRecordDetail,
                loadSavedStory: services.loadSavedStory,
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
            scanRoute = .opening
        case .opening, .ready:
            return
        }

        Task {
            do {
                scanRoute = .ready(try await authentication.ownerForScan())
            } catch {
                scanRoute = .failed(error as? AuthenticationFailure ?? .serviceUnavailable)
            }
        }
    }

    private func emptyTab(_ tab: AppTab, description: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            Text(tab.title)
                .font(Brand.heading(.title))
                .foregroundStyle(Brand.primaryInk)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.\(tab.rawValue)")
            Text(description)
                .foregroundStyle(Brand.mutedInk)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

private struct HomeShell: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    Image(.wordmark)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel("Vinostoria")

                    Rectangle()
                        .aspectRatio(1.35, contentMode: .fit)
                        .overlay {
                            GeometryReader { geometry in
                                Image(.storybook)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                            }
                        }
                        .clipShape(.rect(cornerRadius: 16))
                        .accessibilityHidden(true)
                }

                Text("その一杯には、まだ知らない物語がある。")
                    .font(Brand.heading(.title2))
                    .foregroundStyle(Brand.primaryInk)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.home")
                Text("スキャンしたワインの記録がここに並びます。")
                    .foregroundStyle(Brand.mutedInk)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
    }
}

#Preview("ホーム") {
    AppShell(services: .configured())
}
