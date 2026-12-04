# 照合カタログ500銘柄の検証

[Issue #106](https://github.com/05ryt31/Vinostoria/issues/106) · [400銘柄版のPR](https://github.com/05ryt31/Vinostoria/pull/105)

## 収録と重複検証

フランス16、オーストラリア16、イタリア14、米国14、スペイン14、ニュージーランド13、チリ13銘柄を追加した。ボージョレ、ルガーナ、ガルダ、ルエダなど7産地を産地マスターに加えた。銘柄の代表品種、産地、ラベルの識別語と出典は[カタログ](../supabase/functions/install-mvp-catalog/catalog-expansion.json)で確認できる。

同じ生産者の同じ銘柄は、収穫年・容量・輸出先による表記が違っても1件と数えた。初期・追加カタログ全体に対し、同じIDと、記号・空白・アクセントなどを除いた名称の重複を検査した。公式資料で通常品と産地・仕込みが明確に異なることを確認したリザーヴなどは別銘柄として扱った。

専用ローカルDBに400銘柄版を入れた後、500銘柄版を2回取り込んだ。既存400銘柄のDB上のIDが一致し、2回の取り込みで500銘柄、出典付きプロフィール500件、収穫年未収録488件、ラベル別表記603件を確認した。新たに公開したストーリーは0版。認証情報のない取り込みはHTTP 401を返した。DBテスト349件、DB lint、Denoの型検査、lint、テスト15件が通過した。

## 写真による照合

登録資料や代表画像と別に集めた16枚の写真を使った。複数本が写る場合は対象の1本を切り出し、計28件にした。macOSのApple Visionでアプリと同じ文字認識設定を使い、同じ認識結果を400銘柄版と500銘柄版の照合関数に送った。iPhoneでの撮影は未検証。

| 対象 | 400銘柄版の上位3件に正解 | 500銘柄版の上位3件に正解 | 500銘柄版の誤確定 |
| --- | ---: | ---: | ---: |
| 追加銘柄の写真 | 0/24 | 8/24（33.3%） | 0/24 |
| 未収録の類似銘柄の写真 | — | — | 0/4 |
| 400銘柄版で使った既存銘柄の写真 | 14/24 | 14/24 | 0/24 |
| 登録した識別語を入力した対照 | 0/100 | 100/100 | 0/100 |

追加銘柄の写真では6件で正解が1位だった。圏外の例では、装飾書体、反射、写りの小ささで銘柄や生産者の文字が欠けたり、別の文字として読まれたりした。未収録の類似銘柄は4件中2件に候補が出た。前回の写真28件を同じ専用DBで再比較し、両版で候補と順位が一致した。ルイ・ジャドの対照では登録済みの2023年が自動確定し、未収録の2024年は候補選択に進んだ。銘柄が同じ候補の重複表示は全サンプルで0件だった。

| 写真 | 正解 | 500銘柄版の順位または候補数 | 切り出し画像のSHA-256先頭12桁 |
| --- | --- | ---: | --- |
| [写真01](https://88bamboo.co/cdn/shop/articles/photo_2026-02-27_04.24.39_13b3dd5b-8665-4c99-87f8-9e3ea196a3d7_1280x.jpg?v=1772743848) | `joseph-drouhin/saint-veran` | 1位 | `9056f3fc0126` |
| [写真02](https://88bamboo.co/cdn/shop/articles/photo_2026-02-27_04.24.39_13b3dd5b-8665-4c99-87f8-9e3ea196a3d7_1280x.jpg?v=1772743848) | `joseph-drouhin/beaune-clos-des-mouches-blanc` | 候補3件・正解なし | `d4433a428a3e` |
| [写真03](https://88bamboo.co/cdn/shop/articles/photo_2026-02-27_04.24.39_13b3dd5b-8665-4c99-87f8-9e3ea196a3d7_1280x.jpg?v=1772743848) | `joseph-drouhin/beaune-clos-des-mouches-rouge` | 候補3件・正解なし | `fb732fb6cf8b` |
| [写真04](https://thewineknitter.com/uploads/3/4/7/9/34791843/20200303-111323_orig.jpg) | `zenato/alanera-rosso-veronese` | 1位 | `71616d7c1d97` |
| [写真05](https://thewineknitter.com/uploads/3/4/7/9/34791843/20200303-111323_orig.jpg) | `zenato/ripassa` | 候補3件・正解なし | `9e401f8df3a5` |
| [写真06](https://thewineknitter.com/uploads/3/4/7/9/34791843/20200303-111323_orig.jpg) | `zenato/lugana-san-benedetto` | 候補0件・正解なし | `7059b97b855c` |
| [写真07](https://www.tuscany.co.jp/html/user_data/assets/img/interview/zenato_0.jpg) | `zenato/valpolicella-classico-superiore` | 候補3件・正解なし | `d6c0fd59c488` |
| [写真08](https://www.winetourism.com/files/2021/08/zenato-winery-bottles-of-wine-1-1029x705.jpg) | `zenato/lugana-riserva-sergio-zenato` | 候補3件・正解なし | `02330cfc0b25` |
| [写真09](https://themaritimeexplorer.ca/wp-content/uploads/2024/05/Three-Wines-we-Tasted-scaled.jpg) | `vina-santa-rita/medalla-real-gran-reserva-carmenere` | 1位 | `ff12ef3ec0f2` |
| [写真10](https://themaritimeexplorer.ca/wp-content/uploads/2024/05/Three-Wines-we-Tasted-scaled.jpg) | `vina-santa-rita/casa-real-reserva-especial` | 候補1件・正解なし | `10a6f3c3cd3f` |
| [写真11](https://themaritimeexplorer.ca/wp-content/uploads/2024/05/Three-Wines-we-Tasted-scaled.jpg) | `vina-santa-rita/120-reserva-especial-sauvignon-blanc` | 候補2件・正解なし | `8ce7cc6f15ef` |
| [写真12](https://balibuddies.com/wp-content/uploads/2025/07/bogle_vineyards_back_in_indonesia-1024x683.png) | `bogle-family-vineyards/old-vine-zinfandel` | 候補0件・正解なし | `bb5c7fd0307a` |
| [写真13](https://images.squarespace-cdn.com/content/v1/630f8eec4a39907cb9a84ffc/c967e16b-8896-4298-8728-1ec36e16a6a3/IMG_2731.jpg) | `bogle-family-vineyards/essential-red` | 候補0件・正解なし | `3999274a5e00` |
| [写真14](https://i5.walmartimages.com/asr/bb923f00-751f-4a6a-9443-db8c75545bb1.28cca8ee1c515c7720aba25829e20b6d.jpeg) | `bogle-family-vineyards/california-cabernet-sauvignon` | 候補0件・正解なし | `c1852a5c9966` |
| [写真15](https://horseneckwine.com/cdn/shop/products/PXL_20210903_195849591-PORTRAIT.jpg?v=1630699346) | `darenberg/the-footbolt-shiraz` | 1位 | `15facd568897` |
| [写真16](https://wineology.biz/cdn/shop/files/IMG_4046_f7ee6c01-cf1d-4fa8-9c8f-004fce723d89.jpg?v=1756219223) | `darenberg/the-dead-arm-shiraz` | 候補1件・正解なし | `e8460bb04dbb` |
| [写真17](https://media.cntraveller.com/photos/666187a4e35fe77267e6b5b9/master/w_1600%2Cc_limit/Villa%2520Maria%2520PB%2520Sauvignon%2520Blanc%2520hero%2520product%2520portrait.jpg) | `villa-maria/private-bin-marlborough-sauvignon-blanc` | 候補3件・正解なし | `dba8d6ae3196` |
| [写真18](https://cdn.eventfinda.co.nz/uploads/events/transformed/1573174-686336-35.jpg?v=2) | `villa-maria/earthgarden-marlborough-sauvignon-blanc` | 候補3件・正解なし | `b0bc1d3edab2` |
| [写真19](https://groceries.morrisons.com/images-v3/4b85987b-1398-4173-a0c1-3546047c9d74/012d2fd2-b441-452e-b45d-dabd8357703e/1280x1280.jpg) | `villa-maria/cellar-selection-marlborough-sauvignon-blanc` | 候補3件・正解なし | `48c06c4ece41` |
| [写真20](https://www.marquesderiscal.com/public/Image/2026/2/web.jpg) | `marques-de-riscal/baron-de-chirel-rioja` | 1位 | `87b51d293a5a` |
| [写真21](https://www.marquesderiscal.com/public/Image/2026/2/web.jpg) | `marques-de-riscal/xr-rioja-reserva` | 3位 | `01cd4ecdb98e` |
| [写真22](https://apicms.thestar.com.my/uploads/images/2026/05/29/3931787.jpg) | `bodegas-ramon-bilbao/rioja-crianza` | 1位 | `df660b8d2495` |
| [写真23](https://apicms.thestar.com.my/uploads/images/2026/05/29/3931787.jpg) | `bodegas-ramon-bilbao/rioja-reserva` | 候補3件・正解なし | `1052978ff4ab` |
| [写真24](https://apicms.thestar.com.my/uploads/images/2026/05/29/3931787.jpg) | `bodegas-ramon-bilbao/rioja-gran-reserva` | 3位 | `6b382e56b150` |
| [写真25](https://www.winetourism.com/files/2021/08/zenato-winery-bottles-of-wine-1-1029x705.jpg) | 未収録 | 候補0件 | `9e42038cee1c` |
| [写真26](https://balibuddies.com/wp-content/uploads/2025/07/bogle_vineyards_back_in_indonesia-1024x683.png) | 未収録 | 候補0件 | `5d648b505c7d` |
| [写真27](https://www.marquesderiscal.com/public/Image/2024/10/web-penin-2025_2.jpg) | 未収録 | 候補3件 | `18e8640919cf` |
| [写真28](https://apicms.thestar.com.my/uploads/images/2026/05/29/3931787.jpg) | 未収録 | 候補3件 | `a6b0aebe0924` |


写真25から28は、順にS. Cristinaのルガーナ、Bogle Phantom、Marqués de Riscal XR Rosé、Ramón Bilbao Verdejoを使った。

## 代表画像の保管

追加100銘柄をボトルだけの背景透過PNGに統一した。保存先は既存の非公開Supabase Storageバケット `catalog-image-drafts` の `catalog-500-v1/`。100枚を読み戻し、SHA-256が元のPNGと一致することを確認した。公開URLと匿名資格情報からの読み出しは全画像で拒否された。 [画像の出典と保存先](catalog-expansion-500-images.json)

本番DBへの取り込みとアプリ配信は未実施。
