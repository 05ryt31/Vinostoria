# 照合カタログ50銘柄の検証

2026年12月2日。Issue #78。Phase 2 合流後の `origin/main`（`977cfbb`）を起点に検証した。

## 収録と取り込み

- 国内の正規輸入元と生産者の取扱銘柄を優先した。追加38銘柄の銘柄名、産地、品種、ラベル表記とその出典は [追加カタログ](../supabase/functions/install-mvp-catalog/catalog-expansion.json) にある。国内の取扱確認に使った一覧は [Issue #78](https://github.com/05ryt31/Vinostoria/issues/78) を参照する。
- 新規38銘柄は銘柄単位で収録した。ボトルの年を読めた場合も、収録外の年は銘柄選択後に確認する。銘柄共通の品種には出典に記載された主要品種を登録し、年ごとに変わる補助品種と配合比率は登録しなかった。出典が国までの場合は国表記で登録した。
- 専用ローカルSupabaseでEdge Functionを呼び出した。初回は銘柄50件、収穫年を登録していない銘柄38件、従来の公開ストーリー17版、ラベル別表記84件。再実行後も件数は同じで、追加で公開されたストーリーは0件。認証情報を付けないPOSTは401を返した。
- Supabaseのデータベーステスト349件、スキーマ検査、Denoの型検査・lint・テスト10件が通過した。

## ボトル写真での照合

公開されているボトル写真と正面ラベル画像を、アプリと同じ設定のApple Visionで読み取った。候補は `match_wine_label_v2` が返した銘柄IDを順位付きで比較した。自動確定は、アプリの判定に合わせて、候補の `is_exact` と読み取った年で判定した。

| 写真セット | 上位3候補に正解（拡充前） | 上位3候補に正解（拡充後） | 誤確定 |
| --- | ---: | ---: | ---: |
| 調整に使っていない追加銘柄の写真 | 0/17 | 16/17（94.1%） | 0/17 |
| 同セットの未収録類似品 | 該当なし | 該当なし | 0/4 |
| 照合調整に使った初回セットの追加銘柄 | 0/27 | 26/27 | 0/27 |
| その他の調整用の追加銘柄 | 0/11 | 5/11 | 0/11 |
| 既存銘柄 | 11/12 | 11/12 | 0/12 |

- 調整に使っていない17枚は14銘柄分。照合調整後に別の販売店や別年の画像を集めた。取得を試みた29件のうち8件は画像を取得できなかった。取得した写真のSHA-256は初回セットと重複していない。正解に届かなかった1件はコノスルのピノ・ノワールで、Visionが生産者名と品種名を読み違えた。別の未収録類似品4件のうち2件には候補が出た。
- 調整用の写真も含めて、追加38銘柄すべてを少なくとも1枚で検証した。34銘柄は少なくとも1枚で上位3候補に入った。取りこぼした4銘柄はコノスルのピノ・ノワール、シャルドネ、メルローと、ヴィッラ・ローゼンのリースリング。
- 写真で自動確定した例は0件。自動確定の対照では、既存のルイ・ジャドの登録年2023年を正確に入力すると1件が確定し、未登録の2024年と年不明では確定しなかった。既存のDBテストでノンヴィンテージと年不明を区別する経路も検証した。
- 写真によっては、Visionが創業年やシリーズの初回収穫年を収穫年として返した。例はラベル上の「DESDE 1883」と「FIRST VINTAGE 1991」。追加銘柄ではこの場合も候補選択と年の確認が必要になる。今回の写真検証はmacOS上のVisionとローカルDBで行った。iPhoneでの撮影は未計測。

### 調整に使っていない写真

| 写真 | 期待する銘柄 | 正解順位 | 自動確定 | SHA-256（先頭12桁） |
| --- | --- | ---: | --- | --- |
| [写真1](https://internetwines.com/cdn/shop/products/Cono-Sur-Cabernet-Sauvignon-750-ml_1_grande.png?v=1660336403) | vina-cono-sur/bicicleta-cabernet-sauvignon | 1 | なし | `1208344bd858` |
| [写真2](https://chopiecuador.vtexassets.com/arquivos/ids/160924/Cono-Sur-Bicicleta-Carmenere-750ml.jpg?v=638721177081030000) | vina-cono-sur/bicicleta-carmenere | 1 | なし | `5dd5bfaac3a7` |
| [写真3](https://anbl-1.azureedge.net/img/product/11130-B.jpg?fv=4343A7DCF0FB69EBDA210F4935B064B2) | vina-cono-sur/bicicleta-pinot-noir | — | なし | `b79889908546` |
| [写真4](https://www.bradleysofflicence.ie/wp-content/uploads/2023/10/sursauv__73503.jpg) | vina-cono-sur/bicicleta-sauvignon-blanc | 1 | なし | `1caa6d1a0e90` |
| [写真5](https://acdn-us.mitiendanube.com/stores/001/408/416/products/img_2913-6b2f986479feea476617411917888128-1024-1024.webp) | vina-concha-y-toro/casillero-del-diablo-reserva-cabernet-sauvignon | 1 | なし | `5112c6d0a7cd` |
| [写真6](https://tshop.r10s.jp/wineuki/cabinet/default/08/09/0600002000352_01.jpg) | vina-concha-y-toro/casillero-del-diablo-reserva-sauvignon-blanc | 1 | なし | `0c9964c9458e` |
| [写真7](https://billericaywines.co.uk/cdn/shop/products/image_3ea80ed3-f6a0-48d6-b5d6-f1a488fe7c54_800x.heic?v=1675983843) | vina-concha-y-toro/casillero-del-diablo-reserva-sauvignon-blanc | 1 | なし | `8dcb27f58ae4` |
| [写真8](https://image.rakuten.co.jp/sake-shindobad/cabinet/wine/shiro-wine-2000/sileni-cs-ch-d.jpg) | sileni-estates/cellar-selection-chardonnay | 1 | なし | `bd5a6c65903e` |
| [写真9](https://www.greatgrog.co.uk/wp-content/uploads/2019/05/SILENI-600x1824.jpg) | sileni-estates/cellar-selection-pinot-noir | 1 | なし | `16a45a709705` |
| [写真10](https://sakesanso.com/cdn/shop/files/750ml_700x700_88560707-0401-455e-9752-ba24a011de8c_1200x1200.jpg?v=1713145246) | sileni-estates/cellar-selection-pinot-noir | 1 | なし | `de10ef43dcc3` |
| [写真11](https://www.wina-bachus.pl/11666-pd4_def/sileni-estates-cellar-selection-sauvignon-blanc.jpg) | sileni-estates/cellar-selection-sauvignon-blanc | 1 | なし | `248e51c5409a` |
| [写真12](https://item-shopping.c.yimg.jp/i/n/wineclubsato_4973480-306114_1) | chateau-mercian/yamanashi-koshu | 1 | なし | `dcb2526d83db` |
| [写真13](https://images.squarespace-cdn.com/content/v1/63ff69f10c37111c66ea3363/02cce2a3-bc59-4c5d-a072-71af71ad970b/MuscatBaileyTHumbnail.png) | chateau-mercian/yamanashi-muscat-bailey-a | 1 | なし | `0577ea81da54` |
| [写真14](https://shop.r10s.jp/nihonbudoushuten/cabinet/mercian/101540.jpg) | chateau-mercian/hosaka-muscat-bailey-a | 3 | なし | `5a9ef9353c8a` |
| [写真15](https://wineuki.itembox.cloud/product/269/000000026922/000000026922-01.jpg?size=xl&t=20250205141809&w=MTIwMA) | suntory/from-farm-takayamamura-chardonnay | 1 | なし | `482a7010a806` |
| [写真16](https://japan-wine.direct.suntory.co.jp/cdn/shop/files/DSML22_1800x1800.jpg?v=1757319921) | suntory/from-farm-shiojiri-merlot | 2 | なし | `7e5b13e0229e` |
| [写真17](https://shop.r10s.jp/nihonbudoushuten/cabinet/suntory/101660.jpg) | suntory/from-farm-shiojiri-merlot | 2 | なし | `f6331091c74d` |
| [写真18](https://makeshop-multi-images.akamaized.net/cave/itemimages/000000008674_Hcf0VQn.png) | 未収録 | — | なし | `4b713eb31301` |
| [写真19](https://www.casillerodeldiablo.com/wp-content/uploads/2020/12/cdd_reserva_privada_ca.png) | 未収録 | — | なし | `266031423230` |
| [写真20](https://www.casillerodeldiablo.com/wp-content/uploads/2020/07/cdd-reserva-especial-sb.png) | 未収録 | — | なし | `d76f24c33f79` |
| [写真21](https://www.campoviejo.com/wp-content/uploads/2021/11/Tempranillo_Rose.png) | 未収録 | — | なし | `54faede41b4e` |
