import SwiftUI

struct OnboardingView: View {
    let startScan: () -> Void
    let showHome: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @AccessibilityFocusState(for: .voiceOver) private var focusedHeading: Page?
    @ScaledMetric(relativeTo: .body) private var actionIconWidth = 24.0
    @State private var page: Page = .welcome

    private enum Page: Hashable {
        case welcome
        case features
        case start
    }

    var body: some View {
        ScrollView {
            Group {
                switch page {
                case .welcome: welcome
                case .features: features
                case .start: start
                }
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .defaultScrollAnchor(.top)
        .id(page)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .background(Brand.burgundy.ignoresSafeArea())
        .foregroundStyle(Brand.ivory)
        .task(id: page) { [page] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            focusedHeading = page
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                Image(.onboardingLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: min(76, 184 / displayScale))
                    .accessibilityHidden(true)
                Image(.onboardingWordmark)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 204)
                    .accessibilityLabel("Vinostoria")
                Rectangle().fill(Brand.gold).frame(width: 78, height: 1)
                    .accessibilityHidden(true)
                heading("ようこそ、ワインの物語の世界へ", style: .headline)
                    .accessibilityFocused($focusedHeading, equals: .welcome)
            }
            .padding(.horizontal, 24)
            Image(.onboardingWelcome)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
        }
    }

    private var features: some View {
        VStack(spacing: 16) {
            wordmark
            heading("Vinostoriaでできること")
                .accessibilityFocused($focusedHeading, equals: .features)
            Text("一本のワインから、その背景にある土地・ぶどう・歴史・造り手の物語に出会えます。")
                .font(.subheadline)
                .multilineTextAlignment(.center)

            VStack(spacing: 0) {
                feature(.onboardingScan, symbol: "viewfinder", title: "ラベルを読み取る",
                        description: "ワインのラベルをスキャンして、一本の物語を開く。")
                divider
                feature(.onboardingLand, symbol: "location.north.circle", title: "背景を知る",
                        description: "ぶどう・土地・気候・歴史・造り手など、ワインの世界を深く知る。")
                divider
                feature(.onboardingMap, symbol: "globe", title: "世界を広げる",
                        description: "飲んだワインの産地が地図に刻まれ、自分だけのワインの旅が広がる。")
                divider
                feature(.onboardingCollection, symbol: "book", title: "コレクションを育てる",
                        description: "出会ったワインと発見を記録し、あなただけのコレクションに。")
            }
        }
        .padding(.horizontal, 24)
    }

    private var start: some View {
        VStack(spacing: 20) {
            wordmark

            Image(.onboardingStart)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 837 / displayScale)
                .clipShape(.rect(cornerRadius: 20))
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                heading("最初の1本を見つける")
                    .accessibilityFocused($focusedHeading, equals: .start)
                Text("気になるワインのラベルをスキャンして、Vinostoriaの旅をはじめましょう。")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
            }

            divider
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 16))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                step("スキャン", symbol: "viewfinder", description: "ラベルからワインを認識")
                step("知る", symbol: "location.north.circle", description: "土地・品種・歴史の物語を読む")
                step("記録する", symbol: "book", description: "出会ったワインをコレクションに")
            }
            divider
        }
        .padding(.horizontal, 24)
    }

    private var wordmark: some View {
        Image(.wordmark)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: 176)
            .environment(\.colorScheme, .dark)
            .accessibilityLabel("Vinostoria")
    }

    private func heading(_ title: LocalizedStringKey, style: Font.TextStyle = .title2) -> some View {
        Text(title)
            .font(Brand.heading(style))
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    private var divider: some View {
        Rectangle()
            .fill(Brand.gold.opacity(0.8))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private func feature(
        _ artwork: ImageResource,
        symbol: String,
        title: LocalizedStringKey,
        description: LocalizedStringKey
    ) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Image(artwork)
                .resizable()
                .scaledToFit()
                .frame(width: 104)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.gold) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: symbol)
                    .font(Brand.heading(.body))
                    .labelStyle(OnboardingFeatureLabelStyle())
                Text(description)
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 12)
    }

    private func step(_ title: LocalizedStringKey, symbol: String, description: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(Brand.gold)
                .accessibilityHidden(true)
            heading(title, style: .body)
            Text(description)
                .font(.caption)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        VStack(spacing: 0) {
            switch page {
            case .welcome:
                primary("次へ", id: "onboarding.next") { page = .features }
            case .features:
                primary("次へ", id: "onboarding.next") { page = .start }
                secondary("戻る", id: "onboarding.back") { page = .welcome }
            case .start:
                primary("はじめての1本をスキャン", id: "onboarding.scan", icon: "viewfinder", action: startScan)
                secondary("あとで始める", id: "onboarding.later", action: showHome)
                secondary("戻る", id: "onboarding.back") { page = .features }
            }
        }
        .frame(maxWidth: 472)
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Brand.burgundy)
    }

    private func primary(
        _ title: LocalizedStringKey,
        id: String,
        icon: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if !typeSize.isAccessibilitySize {
                    Group {
                        if let icon {
                            Image(systemName: icon)
                        } else {
                            Color.clear.frame(height: 0)
                        }
                    }
                    .frame(width: actionIconWidth)
                    .accessibilityHidden(true)
                }
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward")
                        .font(.subheadline)
                        .frame(width: actionIconWidth)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .foregroundStyle(Brand.burgundy)
            .contentShape(.capsule)
        }
        .buttonStyle(.glassProminent)
        .tint(Brand.gold)
        .font(.body.weight(.semibold))
        .accessibilityIdentifier(id)
    }

    private func secondary(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .frame(minWidth: 44, minHeight: 44)
                .padding(.horizontal, 8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

private struct OnboardingFeatureLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon
                .foregroundStyle(Brand.gold)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}
