# 照合カタログ300銘柄の検証

[Issue #101](https://github.com/05ryt31/Vinostoria/issues/101) · [200銘柄版のPR](https://github.com/05ryt31/Vinostoria/pull/84)

## 収録と重複検証

フランス18、イタリア18、スペイン15、米国15、オーストラリア10、アルゼンチン10、ニュージーランド7、チリ7銘柄を追加した。銘柄・主な品種・産地・確認したラベル表記と一次資料は[カタログ](../supabase/functions/install-mvp-catalog/catalog-expansion.json)に記録した。主要産地としてローヌ渓谷とアコンカグア・ヴァレーを追加し、品種マスターにヴィオニエ、マルサンヌ、アルネイス、ジンファンデルを追加した。図鑑の収録品種とバッジ付与条件は現行仕様どおり。

生産者と銘柄のIDで数え、同じラベルの収穫年・容量・表記の違いは1銘柄として扱った。Catena ZapataのRiverとRiver Stonesは、出典とラベルを照合して同じ行にまとめた。CIは初期カタログと追加カタログを横断し、重複IDと、記号・空白・欧文アクセントなどを除いた名称が一致する別IDを検出する。文字が大きく異なる商標や改名は出典を使って確認した。

専用ローカルDBで、200銘柄版を取り込んだ後に300銘柄版を2回取り込んだ。既存200銘柄のDB上のIDは同一。300銘柄、出典付きプロフィール300件、収穫年未収録288件、ラベル別表記375件で2回の結果が一致した。300銘柄版で新たに公開されたストーリーは0版。認証情報のない取り込みはHTTP 401。DBテスト349件、DB lint、Denoの型検査、lint、テスト15件が通過した。

## 写真による照合

登録資料や代表画像とは別のボトル写真を使用した。複数のボトルが写る写真は、対象の1本が入るように切り出した。macOSのApple Visionでアプリと同じ文字認識設定を使い、同じ認識結果を200銘柄版と300銘柄版の照合関数に送った。この表はiPhoneでの撮影を含まない。

| 対象 | 200銘柄版の上位3件に正解 | 300銘柄版の上位3件に正解 | 300銘柄版の誤確定 |
| --- | ---: | ---: | ---: |
| 追加銘柄の写真 | 0/19 | 10/19（52.6%） | 0/19 |
| 未収録類似銘柄の写真 | — | — | 0/3 |
| 登録した識別語を入力した対照 | 0/100 | 100/100 | 0/100 |

300銘柄版で写真の1位が正解だったのは10/19件。未収録の類似銘柄は2/3件に候補が出た。撮影条件や銘柄を判断できる文字の読み取り状況で、正解の出方には幅がある。既存のルイ・ジャドの対照では登録済みの2023年が自動確定し、未収録の2024年は候補選択になった。同じ銘柄が候補一覧に2枚以上出る例はなかった。

| 写真 | 正解 | 300銘柄版の順位または候補数 | 切り出し画像のSHA-256先頭12桁 |
| --- | --- | ---: | --- |
| [写真01](https://assets.catawiki.nl/assets/2023/3/23/4/b/0/4b0a9d9b-e5db-4725-a999-0f0476b17476.jpg) | `e-guigal/cote-rotie-la-landonne` | 1 | `7e92cf4e701d` |
| [写真02](https://assets.catawiki.nl/assets/2023/3/23/4/b/0/4b0a9d9b-e5db-4725-a999-0f0476b17476.jpg) | `e-guigal/cote-rotie-la-turque` | 圏外・候補0件 | `dc5f76d15418` |
| [写真03](https://assets.catawiki.nl/assets/2023/3/23/4/b/0/4b0a9d9b-e5db-4725-a999-0f0476b17476.jpg) | `e-guigal/cote-rotie-la-mouline` | 圏外・候補3件 | `f0fa2bc87d34` |
| [写真04](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2024/12/22/2/a/9/2a9dac4c-32a8-4702-bff0-fa44d2915033.jpg) | `marchesi-antinori/tignanello` | 圏外・候補0件 | `523b5e474dd7` |
| [写真05](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2024/12/22/2/a/9/2a9dac4c-32a8-4702-bff0-fa44d2915033.jpg) | `marchesi-antinori/cervaro-della-sala` | 圏外・候補0件 | `250b055e1977` |
| [写真06](https://cdn.sanity.io/images/h7fg0cr3/production/960a66a7d719eb3d4f0936b8781152c275a935a1-1400x1050.jpg) | `marchesi-antinori/solaia` | 1 | `cd08156427ef` |
| [写真07](https://api.finarte.it/api/lotto/immagine/109890) | `marchesi-antinori/guado-al-tasso` | 圏外・候補0件 | `34d3586c5879` |
| [写真08](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2024/11/20/d/a/b/dab2c232-6559-4561-b95b-5b9ea8fcb729.jpg) | `bodegas-muga/prado-enea-gran-reserva` | 1 | `463ac9a38df0` |
| [写真09](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2024/11/20/d/a/b/dab2c232-6559-4561-b95b-5b9ea8fcb729.jpg) | `bodegas-muga/reserva` | 圏外・候補0件 | `72ecd16418ff` |
| [写真10](https://img1.wsimg.com/isteam/ip/48087998-d337-4400-bbe1-9efc210a9020/stags%20leaps%20wine%20cellar.jpg) | `stags-leap-wine-cellars/slv-cabernet-sauvignon` | 1 | `62b610c8b256` |
| [写真11](https://img1.wsimg.com/isteam/ip/48087998-d337-4400-bbe1-9efc210a9020/stags%20leaps%20wine%20cellar.jpg) | `stags-leap-wine-cellars/cask-23-cabernet-sauvignon` | 1 | `6359d805232d` |
| [写真12](https://img1.wsimg.com/isteam/ip/48087998-d337-4400-bbe1-9efc210a9020/stags%20leaps%20wine%20cellar.jpg) | `stags-leap-wine-cellars/fay-cabernet-sauvignon` | 1 | `9de23e9eb1f1` |
| [写真13](https://media.nicks.com.au/products/0b91d0a8/2018-henschke-keyneton-euphonium-red.jpg) | `henschke/keyneton-euphonium` | 圏外・候補3件 | `24a94c12c51f` |
| [写真14](https://cdn.apartmenttherapy.info/image/upload/f_auto%2Cq_auto%3Aeco%2Cw_730/k/archive/366a0efe6272f57798901abcb4eaea3ffa2116a4) | `cloudy-bay/te-koko` | 1 | `eb92537abc7e` |
| [写真15](https://sebarios.com.ar/wp-content/uploads/2023/11/adrianna-768x911.jpg) | `catena-zapata/adrianna-white-bones-chardonnay` | 1 | `1d5706feece1` |
| [写真16](https://cdn.api.wine-locals.com/guide/images/errazuriz29_2bc2a18fb7.jpg) | `vina-errazuriz/don-maximiano-founders-reserve` | 圏外・候補0件 | `6f5b2c452e7a` |
| [写真17](https://cdn.api.wine-locals.com/guide/images/errazuriz29_2bc2a18fb7.jpg) | `vina-errazuriz/kai` | 1 | `36f6f446064d` |
| [写真18](https://cdn.api.wine-locals.com/guide/images/errazuriz29_2bc2a18fb7.jpg) | `vina-errazuriz/la-cumbre` | 1 | `e0a8f9ae7676` |
| [写真19](https://api.errazuriz.com/storage/files/blogs/banners/Las-Pizarras-Chardonnay-2021-acclaimed-as-one-of-the-Top-100-Wines-of-Chile-2023-by-James-Suckling.jpg?time=324234) | `vina-errazuriz/las-pizarras-chardonnay` | 圏外・候補0件 | `7a21fec36f2b` |
| [写真20](https://www.guigal.com/wp-content/uploads/GUIGAL-Cote-Rotie-La-Reynarde-2026.png) | 未収録 | 圏外・候補3件 | `5a3647630674` |
| [写真21](https://wineclub.vietti.com/wp-content/uploads/2025/02/BAROLO-CASTIGLIONE-no-annata.png) | 未収録 | 圏外・候補0件 | `e50b9d2010fa` |
| [写真22](https://dist2.imagewave.pictures/3kmdtc-2qZYe8GURWKYsYw/F2rxnS2tUBpSY2r29qJxYT/public) | 未収録 | 圏外・候補1件 | `5f7f4870dec0` |

## 代表画像の保管

追加100銘柄のボトル画像を背景透過PNGに統一した。画像の出典、寸法、Storageパス、SHA-256は[画像一覧](catalog-expansion-300-images.json)に記録した。保存先は既存の非公開Supabase Storageバケット `catalog-image-drafts` の `catalog-300-v1/`。100枚の読み戻しとSHA-256の一致を確認した。公開URLと匿名資格情報からの読み出しは、全画像で拒否された。カタログの取り込みは専用ローカルDBで検証した。
