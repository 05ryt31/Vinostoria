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
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: AppTab = .home
    @State private var showingScan = false

    var body: some View {
        TabView(selection: $selection) {
            Tab(value: .home) {
                HomeShell()
                    .background(surface, ignoresSafeAreaEdges: .all)
                    .toolbarVisibility(.hidden, for: .tabBar)
            }
            Tab(value: .worldMap) {
                emptyTab(.worldMap, description: "記録したワインの産地が地図に広がります。")
            }
            Tab(value: .encyclopedia) {
                emptyTab(.encyclopedia, description: "ぶどうの品種やワイン用語を調べられる場所です。")
            }
            Tab(value: .myPage) {
                emptyTab(.myPage, description: "プロフィールや設定を確認できる場所です。")
            }
        }
        .tabViewStyle(.tabBarOnly)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBar(selection: $selection) {
                showingScan = true
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        .background(surface, ignoresSafeAreaEdges: .all)
        .fullScreenCover(isPresented: $showingScan) {
            ScanShell()
        }
    }

    private var surface: Color {
        colorScheme == .dark ? Brand.burgundy : Brand.paper
    }

    private func emptyTab(_ tab: AppTab, description: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            Text(tab.title)
                .font(Brand.heading(.title))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.\(tab.rawValue)")
            Text(description)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(surface, ignoresSafeAreaEdges: .all)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

private struct HomeShell: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("ホーム")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("screen.home")

                VStack(spacing: 0) {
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
                        .clipped()
                        .accessibilityHidden(true)
                }
                .clipShape(.rect(cornerRadius: 16))

                Text("その一杯には、まだ知らない物語がある。")
                    .font(Brand.heading(.title2))
                    .accessibilityAddTraits(.isHeader)
                Text("スキャンしたワインの記録がここに並びます。")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ScanShell: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("ボトルスキャン", systemImage: "viewfinder")
                    .accessibilityIdentifier("screen.scan")
            } description: {
                Text("ボトルを撮影するための画面です。")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("閉じる", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("scan.close")
                }
            }
        }
    }
}

#Preview("ホーム") {
    AppShell()
}
