# 照合カタログ100銘柄の検証

[Issue #81](https://github.com/05ryt31/Vinostoria/issues/81) · [50銘柄版の検証](catalog-expansion-qa.md)

## 収録と取り込み

国内の正規輸入元が掲載している50銘柄を追加した。内訳はフランス11、スペイン12、イタリア7、オーストラリア6、チリ9、南アフリカ5。生産者と銘柄の組み合わせで数え、同銘柄の年違いを重複計上しない。銘柄、国、産地、主要品種、ラベル表記と出典は[追加カタログ](../supabase/functions/install-mvp-catalog/catalog-expansion.json)にある。

既存の取り込み関数を専用のローカルSupabaseに接続した。50銘柄版の取り込み後に100銘柄版を2回呼び出した。2回目も銘柄100件、出典付きプロフィール100件、年未収録88件、ラベル別表記140件、公開済みストーリー17版だった。100銘柄版の実行で公開されたストーリーは0版。認証情報を付けない取り込みはHTTP 401だった。

10品種を銘柄情報に追加した。図鑑収録まで、これらの品種は品種の発見数と品種バッジに加算されない。既存のDBテスト349件、DBスキーマ検査、Denoの型検査とlint、Denoテスト10件が通過した。

## 写真での照合

登録に使った輸入元の商品画像とは別に、生産者や輸入元のブランドサイトでボトル写真を集めた。画像のハッシュと、背景を白に揃えた後の縮小画像の画素差で比較し、元画像に近い4枚を除いた。同一の写真セットからmacOS上のApple Visionで文字と年を読み取り、50銘柄版と100銘柄版の `match_wine_label_v2` で比較した。実機での撮影は今回の測定に含めていない。

| 写真 | 50銘柄版の上位3件に正解 | 100銘柄版の上位3件に正解 | 100銘柄版の誤確定 |
| --- | ---: | ---: | ---: |
| 新規収録銘柄23枚 | 0/23 | 17/23（73.9%） | 0/23 |
| 未収録類似品7枚 | — | — | 0/7 |

100銘柄版の1位正解は15/23。未収録類似品のうち6/7枚には候補が出た。写真で自動確定した例は0件。登録済みのルイ・ジャド2023年を文字入力した対照では自動確定し、未収録の2024年と新規銘柄の年未収録の対照では候補選択に進んだ。

6件の取りこぼしでは、ピーツ・ピュア3件の品種名と、トルマレスカ2件のラベルの読み取りに誤りがあった。パソ・ダス・ブルーシャスの写真は認識できた文字が0行だった。

| 写真 | 期待銘柄 | 100銘柄版での正解順位または候補数 | 画像SHA-256先頭12桁 |
| --- | --- | ---: | --- |
| [写真1](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_cs.png) | montes/alpha-cabernet-sauvignon | 1 | `d9be3a19c096` |
| [写真2](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_me.png) | montes/alpha-merlot | 1 | `3c8ac7e2290f` |
| [写真3](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_pn.png) | montes/alpha-pinot-noir | 1 | `82f5097efe1a` |
| [写真4](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_sy.png) | montes/alpha-syrah | 1 | `7413e5018c2e` |
| [写真5](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_ch.png) | montes/alpha-chardonnay | 1 | `9c168b0674e8` |
| [写真6](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_SHIRAZ-700x1647.jpg) | duxton-vineyards/petes-pure-shiraz | 1 | `fd9a477d46eb` |
| [写真7](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_CABERNET-SAUVIGNON-700x1647.jpg) | duxton-vineyards/petes-pure-cabernet-sauvignon | 1 | `2e830381d3eb` |
| [写真8](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_PINOT-NOIR-700x1647.jpg) | duxton-vineyards/petes-pure-pinot-noir | — | `7ea7074ecdeb` |
| [写真9](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_CHARDONNAY-700x1647.jpg) | duxton-vineyards/petes-pure-chardonnay | — | `c58e989f48eb` |
| [写真10](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_SAUVIGNON-BLANC-700x1647.jpg) | duxton-vineyards/petes-pure-sauvignon-blanc | — | `b6e0310ceae9` |
| [写真11](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_PINOT-GRIGIO-700x1647.jpg) | duxton-vineyards/petes-pure-pinot-grigio | 1 | `4b48f18ee3d0` |
| [写真12](https://www.moutoncadet.com/wp-content/uploads/2023/11/MC-RGE-1.png) | baron-philippe-de-rothschild/mouton-cadet-rouge | 1 | `00340ed84130` |
| [写真13](https://www.moutoncadet.com/wp-content/uploads/2023/11/MC-BLC-1.png) | baron-philippe-de-rothschild/mouton-cadet-blanc | 3 | `46ca1accbbec` |
| [写真14](https://www.moutoncadet.com/wp-content/uploads/2023/11/MC-ROSE.png) | baron-philippe-de-rothschild/mouton-cadet-rose | 2 | `8cb4bb8d4414` |
| [写真15](https://tormaresca.it/wp-content/uploads/2022/10/still-neprica-primitivo.jpg) | tormaresca/neprica-primitivo | 1 | `be8a80e839f7` |
| [写真16](https://tormaresca.it/wp-content/uploads/2022/10/still-neprica-negroamaro.jpg) | tormaresca/neprica-negroamaro | 1 | `7aebe70b4cf0` |
| [写真17](https://tormaresca.it/wp-content/uploads/2022/10/still-chardonnay.jpg) | tormaresca/tormaresca-chardonnay | — | `1f085443260b` |
| [写真18](https://tormaresca.it/wp-content/uploads/2022/09/still-fichimori.jpg) | tormaresca/fichimori | 1 | `76743867190e` |
| [写真19](https://tormaresca.it/wp-content/uploads/2022/10/still-calafuria-2023.jpg) | tormaresca/calafuria | — | `e85d3a6bd8cd` |
| [写真20](https://www.torres.es/sites/default/files/2025-12/DSC02049_v2.jpg) | familia-torres/sangre-de-toro-original | 1 | `5960e5d13381` |
| [写真21](https://www.torres.es/sites/default/files/2022-01/Pazo%20das%20Bruxas_1_950x878px.jpg) | familia-torres/pazo-das-bruxas | — | `ad0afad8e1ba` |
| [写真22](https://www.torres.es/sites/default/files/2024-06/Familia%20Torres_Celeste%20Crianza_2020_Hotel%20Serras%20BCN%20%285%29_0.jpg) | familia-torres/celeste-crianza | 1 | `482c7f182216` |
| [写真23](https://www.leopardsleap.co.za/cdn/shop/products/SPECIAL-EDITION-PINOTAGE-2017_450x_crop_center.png) | leopards-leap/special-edition-pinotage | 1 | `44e68efe22d6` |
| [写真24](https://www.monteswines.com/static/public/images/vinos/botella/img_botella_alpha_ma.png) | 未収録 | 候補3件 | `9c35bece6adc` |
| [写真25](https://www.petespure.com.au/wp-content/uploads/2024/06/PETES-PURE_ROSE-700x1647.jpg) | 未収録 | 候補1件 | `b50a82841b65` |
| [写真26](https://www.moutoncadet.com/wp-content/uploads/2023/11/MC-BIO.png) | 未収録 | 候補3件 | `44f914cac99c` |
| [写真27](https://tormaresca.it/wp-content/uploads/2022/05/still-neprica-rose-1.jpg) | 未収録 | 候補3件 | `7c03f933282a` |
| [写真28](https://www.torres.es/sites/default/files/2025-06/celeste_reserva_sa_150ppp.png) | 未収録 | 候補1件 | `977a449bc1a4` |
| [写真29](https://www.torres.es/sites/default/files/2026-09/pdb_godello_25_sa_300ppp.png) | 未収録 | 候補3件 | `13367b6763a4` |
| [写真30](https://www.asahibeer.co.jp/brand/alpaca/lineup/img/lineup/bottles/b7.png) | 未収録 | 候補0件 | `a750d6501aed` |

## 代表画像の保管

追加50銘柄の代表画像50枚をボトルだけの透過PNGにした。非公開のSupabase Storageに置き、50枚のダウンロード結果とSHA-256の一致、公開・匿名のダウンロード拒否を確認した。[画像一覧](catalog-expansion-100-images.json)に銘柄、生産者または輸入元の掲載ページ、元画像、保存先とSHA-256を記録した。

今回の保存先は `catalog-image-drafts/catalog-100-v1/`。これまでに保管した初期12枚と合わせて62枚。#79で追加した38銘柄の代表画像は保管件数に含めていない。画像の掲載条件を確認したうえで配信に使う。今回のカタログ取り込みはローカルの検証DBで実施した。
