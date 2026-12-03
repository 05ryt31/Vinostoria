import SwiftUI
import UIKit

struct OnboardingView: View {
    let startScan: () -> Void
    let showHome: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState(for: .voiceOver) private var focusedHeading: Page?
    @FocusState private var nicknameFocused: Bool
    @ScaledMetric(relativeTo: .body) private var actionIconWidth = 24.0
    @AppStorage(AccountDisplayName.deviceStorageKey) private var savedNickname: String?
    @AppStorage("vinostoria.onboardingWineFrequency") private var savedFrequency: String?
    @State private var page: Page = .welcome
    @State private var nickname = ""
    @State private var nicknameField: UITextField?
    @State private var frequency: WineFrequency?

    private enum Page: Int, CaseIterable {
        case welcome
        case features
        case survey
        case start
    }

    private var canAdvanceFromSurvey: Bool {
        frequency != nil && AccountDisplayName(nickname) != nil
    }

    var body: some View {
        TabView(selection: $page) {
            scrollPage { welcome }.tag(Page.welcome)
            scrollPage { features }.tag(Page.features)
            scrollPage { survey }.tag(Page.survey)
            // Exclude the scan page from the pager while the survey is incomplete.
            if canAdvanceFromSurvey {
                scrollPage { start }.tag(Page.start)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .background(Brand.burgundy.ignoresSafeArea())
        .foregroundStyle(Brand.ivory)
        .preferredColorScheme(.dark)
        .onChange(of: page) { previous, current in
            guard previous == .survey else { return }
            finishEditingNickname()
            if current == .start, !canAdvanceFromSurvey { page = .survey }
        }
        .task(id: page) { [page] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            focusedHeading = page
        }
    }

    private func scrollPage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .defaultScrollAnchor(.top)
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

    private var survey: some View {
        VStack(spacing: 16) {
            surveyHeader

            VStack(alignment: .leading, spacing: 19) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("なんとお呼びすればよいですか？（任意）")
                        .font(.subheadline.weight(.medium))
                        .accessibilityHidden(true)

                    TextField(
                        "なんとお呼びすればよいですか？（任意）",
                        text: $nickname,
                        prompt: Text("みさき").foregroundStyle(Brand.ivory.opacity(0.55))
                    )
                    .textContentType(.nickname)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($nicknameFocused)
                    .onSubmit(finishEditingNickname)
                    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { event in
                        guard page == .survey, let field = event.object as? UITextField,
                              field.textContentType == .nickname else { return }
                        nicknameField = field
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { event in
                        if event.object as? UITextField === nicknameField { nicknameField = nil }
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .background(Brand.burgundy, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Brand.gold.opacity(0.65)) }
                    .accessibilityIdentifier("onboarding.nickname")

                    Text(AccountDisplayName(nickname) == nil
                         ? "呼び名は1行、\(AccountDisplayName.maxLength)文字以内で入力してください。"
                         : "あとから変更できます。")
                        .font(.caption)
                        .foregroundStyle(Brand.ivory.opacity(0.76))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("普段、どれくらいワインを飲みますか？")
                        .font(.subheadline.weight(.medium))
                        .accessibilityAddTraits(.isHeader)

                    ForEach(WineFrequency.allCases, id: \.self) { option in
                        frequencyOption(option)
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var surveyHeader: some View {
        VStack(spacing: 10) {
            wordmark
                .padding(.bottom, 4)
            heading("あなたとワインの物語", style: .title)
                .accessibilityFocused($focusedHeading, equals: .survey)
            VStack(spacing: 2) {
                Text("ご自身について、少し教えて下さい。")
                Text("あなたらしいワインの旅をはじめましょう。")
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            Image(.onboardingVineyard)
                .resizable()
                .scaledToFit()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: Brand.burgundy, location: 0),
                            .init(color: Brand.burgundy.opacity(0.86), location: 0.32),
                            .init(color: Brand.burgundy.opacity(0.70), location: 0.52),
                            .init(color: Brand.burgundy.opacity(0.18), location: 0.70),
                            .init(color: Brand.burgundy.opacity(0.21), location: 0.88),
                            .init(color: Brand.burgundy, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
        }
    }

    private func frequencyOption(_ option: WineFrequency) -> some View {
        let selected = frequency == option
        return Button {
            finishEditingNickname()
            frequency = option
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(.subheadline.weight(.medium))
                    Text(option.detail)
                        .font(.caption)
                        .foregroundStyle(Brand.ivory.opacity(0.76))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Brand.gold.opacity(selected ? 1 : 0.62))
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .background(Brand.gold.opacity(selected ? 0.16 : 0.04), in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Brand.gold.opacity(selected ? 1 : 0.42))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.frequency.\(option.rawValue)")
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
        VStack(spacing: 10) {
            progress
            if page == .start {
                VStack(spacing: 0) {
                    primary("はじめての1本をスキャン", id: "onboarding.scan", icon: "viewfinder") {
                        complete(startScan)
                    }
                    secondary("あとで始める", id: "onboarding.later") {
                        complete(showHome)
                    }
                }
            } else {
                primary("次へ", id: "onboarding.next", enabled: page != .survey || canAdvanceFromSurvey) {
                    movePage(by: 1)
                }
            }
        }
        .frame(maxWidth: 472)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Brand.burgundy)
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(Page.allCases, id: \.self) { step in
                Circle()
                    .fill(step == page ? Brand.gold : Brand.ivory.opacity(0.38))
                    .frame(width: step == page ? 8 : 6, height: step == page ? 8 : 6)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("オンボーディングの進捗")
        .accessibilityValue("\(page.rawValue + 1) / \(Page.allCases.count)")
        .accessibilityIdentifier("onboarding.progress")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: movePage(by: 1)
            case .decrement: movePage(by: -1)
            @unknown default: break
            }
        }
    }

    private func movePage(by offset: Int) {
        if page == .survey { finishEditingNickname() }
        guard let destination = Page(rawValue: page.rawValue + offset),
              destination != .start || canAdvanceFromSurvey else { return }
        withAnimation(reduceMotion ? nil : .easeInOut) { page = destination }
    }

    private func finishEditingNickname() {
        if let nicknameField {
            nicknameField.unmarkText()
            nickname = nicknameField.text ?? nickname
        }
        nicknameFocused = false
    }

    private func complete(_ action: () -> Void) {
        guard let frequency, let displayName = AccountDisplayName(nickname) else { return }
        savedNickname = displayName.value
        savedFrequency = frequency.rawValue
        action()
    }

    private func primary(
        _ title: LocalizedStringKey,
        id: String,
        icon: String? = nil,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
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
            .frame(minHeight: 52)
            .foregroundStyle(Brand.burgundy)
            .contentShape(.capsule)
        }
        return Group {
            if enabled {
                button
                    .buttonStyle(.glassProminent)
                    .tint(Brand.gold)
            } else {
                button
                    .buttonStyle(.plain)
                    .padding(.vertical, 7)
                    .background(Brand.ivory.opacity(0.60), in: .capsule)
            }
        }
        .disabled(!enabled)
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

private enum WineFrequency: String, CaseIterable {
    case rarely
    case occasional
    case monthly
    case onceOrTwiceAWeek = "weekly"
    case threeOrMoreTimesAWeek = "frequent"

    var title: LocalizedStringKey {
        switch self {
        case .rarely: "ほとんど飲まない"
        case .occasional: "特別な日やイベントで"
        case .monthly: "月に数回"
        case .onceOrTwiceAWeek: "週に1〜2回"
        case .threeOrMoreTimesAWeek: "週に3回以上"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .rarely: "これからワインを知りたい"
        case .occasional: "食事やお祝いのときに"
        case .monthly: "ときどきワインを楽しむ"
        case .onceOrTwiceAWeek: "日常の楽しみのひとつ"
        case .threeOrMoreTimesAWeek: "普段からワインを楽しむ"
        }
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
