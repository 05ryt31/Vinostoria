import SwiftUI

#if DEBUG
#Preview("共通部品 ライト") {
    DesignSystemPreview()
        .preferredColorScheme(.light)
}

#Preview("共通部品 ダーク") {
    DesignSystemPreview()
        .preferredColorScheme(.dark)
}

private struct DesignSystemPreview: View {
    @State private var unrated: WineRating?
    @State private var rated: WineRating? = .four
    @State private var unset: Double?
    @State private var set: Double? = 0.4
    @State private var selection: AppTab = .home
    @State private var showingScan = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("かんたん記録")
                    .font(Brand.heading(.title2))
                    .accessibilityAddTraits(.isHeader)
                RatingStars(rating: $unrated)
                RatingStars(rating: $rated)
                SliderRow(title: "重さ", lowerLabel: "軽い", upperLabel: "重い", value: $unset)
                SliderRow(title: "口あたり", lowerLabel: "すっきり", upperLabel: "まろやか", value: $set)

                BottleRecordCard(
                    photo: Image(.storybook),
                    name: "ブルゴーニュ",
                    producer: "ルイ・ジャド",
                    region: "ブルゴーニュ",
                    grape: "ピノ・ノワール",
                    vintage: "2021",
                    rating: .four,
                    tastedOn: Date(timeIntervalSince1970: 1_760_745_600)
                )
                ConnectionCard(
                    photo: nil,
                    previousBottle: "以前飲んだサンタ・バーバラのピノ・ノワール",
                    connection: "同じぶどう品種。前の1本はカリフォルニアで育ちました。"
                )

                StoryCard(
                    topic: .grape(discovery: .init(number: .first, text: "赤い果実を思わせる香り")),
                    explanation: "ピノ・ノワールは、さくらんぼのような赤い果実の香りが出やすいぶどうです。",
                    plainWording: "ピノ・ノワールは、ぶどうの品種名です。",
                    source: "ブルゴーニュワイン委員会"
                )
                StoryCard(
                    topic: .land(discovery: .init(number: .second, text: "斜面に広がるぶどう畑")),
                    explanation: "フランスのブルゴーニュでは、斜面を使ったぶどう畑が見られます。",
                    source: "ブルゴーニュワイン委員会"
                )
                StoryCard(
                    topic: .maker(discovery: .init(number: .third, text: "樽とステンレスで変わる味わい")),
                    explanation: "ワインを寝かせる容器によって、香りや味の出方が変わります。",
                    source: "デザイン確認用の例文"
                )
                StoryCard(
                    topic: .glass(tastingFocus: "最初の一口は、果実の香りとすっきりした後味に注目。"),
                    explanation: "果実の香りと、口に含んだときのすっきりした後味を楽しめます。",
                    source: "デザイン確認用の例文"
                )
            }
            .foregroundStyle(Brand.primaryInk)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBar(selection: $selection) {
                showingScan = true
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .alert("ボトルをスキャン", isPresented: $showingScan) {
            Button("閉じる", role: .cancel) {}
        }
    }
}
#endif
