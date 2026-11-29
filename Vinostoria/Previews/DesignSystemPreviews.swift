import SwiftUI

#if DEBUG
#Preview("ボトルとつながり") {
    VStack(spacing: 16) {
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
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Brand.paper)
}

#Preview("ストーリーカード") {
    ScrollView {
        VStack(spacing: 16) {
            StoryCard(
                theme: .grape,
                explanation: "ピノ・ノワールは、さくらんぼのような赤い果実の香りが出やすいぶどうです。",
                plainWording: "ピノ・ノワールは、ぶどうの品種名です。",
                highlight: .discovery(.first, "赤い果実を思わせる香り"),
                source: "ブルゴーニュワイン委員会"
            )
            StoryCard(
                theme: .land,
                explanation: "フランスのブルゴーニュでは、斜面を使ったぶどう畑が見られます。",
                highlight: .discovery(.second, "斜面に広がるぶどう畑"),
                source: "ブルゴーニュワイン委員会"
            )
            StoryCard(
                theme: .maker,
                explanation: "ワインを寝かせる容器によって、香りや味の出方が変わります。",
                highlight: .discovery(.third, "樽とステンレスで変わる味わい"),
                source: "デザイン確認用の例文"
            )
            StoryCard(
                theme: .glass,
                explanation: "果実の香りと、口に含んだときのすっきりした後味を楽しめます。",
                highlight: .tastingFocus("最初の一口は、果実の香りとすっきりした後味に注目。"),
                source: "デザイン確認用の例文"
            )
        }
        .padding(24)
    }
    .background(Brand.paper)
}

#Preview("星評価と任意のスライダー") {
    RatingControlsPreview()
}

private struct RatingControlsPreview: View {
    @State private var unrated: WineRating?
    @State private var rated: WineRating? = .four
    @State private var unset: Double?
    @State private var set: Double? = 0.4

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                RatingStars(rating: $unrated)
                RatingStars(rating: $rated)
                SliderRow(title: "重さ", lowerLabel: "軽い", upperLabel: "重い", value: $unset)
                SliderRow(title: "口あたり", lowerLabel: "すっきり", upperLabel: "まろやか", value: $set)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Brand.burgundy)
        .preferredColorScheme(.dark)
    }
}
#endif
