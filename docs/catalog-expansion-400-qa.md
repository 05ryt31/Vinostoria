# 照合カタログ400銘柄の検証

[Issue #104](https://github.com/05ryt31/Vinostoria/issues/104) · [300銘柄版のPR](https://github.com/05ryt31/Vinostoria/pull/103)

## 収録と重複検証

ドイツ16、ポルトガル14、南アフリカ14、フランス12、イタリア12、スペイン12、オーストラリア10、アルゼンチン10銘柄を追加した。銘柄、代表品種、産地、ラベルの識別語と出典を[カタログ](../supabase/functions/install-mvp-catalog/catalog-expansion.json)に記録した。産地マスターにナーエ、ドウロ、アレンテージョ、ステレンボッシュ、スワートランドを追加した。

同じ生産者の同じ銘柄は、収穫年・容量・輸出先による表記の違いを含めて1件と数えた。色や仕込みが異なるワインは生産者資料で区別した。CIは初期・追加カタログ全体を照合し、同じIDと、記号・空白・アクセントなどを除いた名称の重複を検出する。商標や表記が大きく異なる場合は出典を確認した。

専用ローカルDBに300銘柄版を入れた後、400銘柄版を2回取り込んだ。既存300銘柄のDB上のIDが一致し、2回の取り込みで400銘柄、出典付きプロフィール400件、収穫年未収録388件、ラベル別表記483件を確認した。新たに公開したストーリーは0版。認証情報のない取り込みはHTTP 401を返した。DBテスト349件、DB lint、Denoの型検査、lint、テスト15件が通過した。

## 写真による照合

銘柄登録や代表画像の作成に使った画像と別のボトル写真を集めた。複数本が写る写真は対象の1本を切り出した。macOSのApple Visionでアプリと同じ文字認識設定を使い、同じ認識結果を300銘柄版と400銘柄版の照合関数に送った。iPhoneでの撮影とOCRは未検証。

| 対象 | 300銘柄版の上位3件に正解 | 400銘柄版の上位3件に正解 | 400銘柄版の誤確定 |
| --- | ---: | ---: | ---: |
| 追加銘柄の写真 | 0/24 | 13/24（54.2%） | 0/24 |
| 未収録の類似銘柄の写真 | — | — | 0/4 |
| 300銘柄版で使った既存銘柄の写真 | 9/19 | 9/19 | 0/19 |
| 登録した識別語を入力した対照 | 0/100 | 100/100 | 0/100 |

追加銘柄の写真で正解が出た13件はすべて1位だった。前回の写真22件を再比較し、候補の顔ぶれと順位は両版で一致した。未収録類似銘柄の写真4件中2件に候補が出た。圏外の例では、産地名や銘柄を識別する文字が欠けたほか、生産者名の誤読もあった。ルイ・ジャドの対照では登録済みの2023年が自動確定し、未収録の2024年は候補選択に進んだ。銘柄が同じ候補の重複表示は全サンプルで0件だった。

| 写真 | 正解 | 400銘柄版の順位または候補数 | 切り出し画像のSHA-256先頭12桁 |
| --- | --- | ---: | --- |
| [写真01](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2023/1/29/b/1/1/b118ebe3-363e-467c-8c4c-d5c30dc988cf.jpg) | `m-chapoutier/ermitage-le-meal-blanc` | 候補3件・正解なし | `a1ae2659a2ec` |
| [写真02](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2023/1/29/b/1/1/b118ebe3-363e-467c-8c4c-d5c30dc988cf.jpg) | `m-chapoutier/ermitage-le-pavillon` | 候補0件・正解なし | `0acb7e73d3ff` |
| [写真03](https://assets.catawiki.com/image/cw_normal/plain/assets/catawiki/assets/2023/1/29/b/1/1/b118ebe3-363e-467c-8c4c-d5c30dc988cf.jpg) | `m-chapoutier/ermitage-lermite-rouge` | 候補0件・正解なし | `ef23d902dbce` |
| [写真04](https://images.squarespace-cdn.com/content/v1/5ca6398d3560c341f4e396e6/1648919043134-YDS8QKAKWVVNB9RZXFAQ/1B0C118E-30AD-46E2-BF90-6E30572ED22F.jpeg?format=1000w) | `quinta-do-crasto/touriga-nacional` | 1位 | `73a297c47689` |
| [写真05](https://www.wineberserkers.com/uploads/db0731/original/3X/a/7/a7489db176e7d547dea0c1f9cfd9f57cace69bb4.jpeg) | `cvne/imperial-reserva` | 1位 | `3fbc29c665bf` |
| [写真06](https://www.wineberserkers.com/uploads/db0731/original/3X/a/7/a7489db176e7d547dea0c1f9cfd9f57cace69bb4.jpeg) | `cvne/imperial-gran-reserva` | 1位 | `bcafe81f113c` |
| [写真07](https://www.wineberserkers.com/uploads/db0731/original/3X/a/7/a7489db176e7d547dea0c1f9cfd9f57cace69bb4.jpeg) | 未収録 | 候補1件 | `e02bee3f8e66` |
| [写真08](https://assets.catawiki.com/image/pr%3Acw_ldp_l/plain/assets/catawiki/assets/2024/1/5/9/9/4/99452975-d021-4dfc-8103-493d6ce044aa.jpg) | `weingut-doennhoff/hermannshoehle-riesling-gg` | 候補1件・正解なし | `f6cacd94561b` |
| [写真09](https://assets.catawiki.com/image/pr%3Acw_ldp_l/plain/assets/catawiki/assets/2024/1/5/9/9/4/99452975-d021-4dfc-8103-493d6ce044aa.jpg) | `weingut-doennhoff/dellchen-riesling-gg` | 候補0件・正解なし | `03f261fdeddb` |
| [写真10](https://1.bp.blogspot.com/-f8lmiraBseU/XdPhDlTPaHI/AAAAAAABf_Y/a0QWt3CKUKoSQvNtTwdqt-TndqXUeqOhwCLcBGAsYHQ/s1600/1104.JPG) | `weingut-doennhoff/riesling-trocken` | 1位 | `33098964d845` |
| [写真11](https://1.bp.blogspot.com/-f8lmiraBseU/XdPhDlTPaHI/AAAAAAABf_Y/a0QWt3CKUKoSQvNtTwdqt-TndqXUeqOhwCLcBGAsYHQ/s1600/1104.JPG) | `weingut-doennhoff/tonschiefer-riesling-trocken` | 候補1件・正解なし | `16fb58124460` |
| [写真12](https://1.bp.blogspot.com/-f8lmiraBseU/XdPhDlTPaHI/AAAAAAABf_Y/a0QWt3CKUKoSQvNtTwdqt-TndqXUeqOhwCLcBGAsYHQ/s1600/1104.JPG) | 未収録 | 候補1件 | `054aecf16630` |
| [写真13](https://www.caffetteriastazione.it/cdn/shop/products/Mormoreto-2019-Marchesi-Frescobaldi-Cassa-Legno-6-Bottiglie_80159d7f-0acd-4a42-ad84-c82eaf0bcb28_550x550.jpg?v=1695022212) | `frescobaldi/mormoreto` | 候補0件・正解なし | `a6e955b629e3` |
| [写真14](https://www.briceandburnett.co.za/media/wysiwyg/offers/img-kanonkop-cta-011123.jpg) | `kanonkop/black-label-pinotage` | 候補3件・正解なし | `b688f52530c1` |
| [写真15](https://cdn.shopify.com/s/files/1/0077/7568/2627/files/Kanonkop-range-1024x769.jpg) | `kanonkop/kadette-cape-blend` | 候補0件・正解なし | `a984b6b7ba7a` |
| [写真16](https://cdn.shopify.com/s/files/1/0077/7568/2627/files/Kanonkop-range-1024x769.jpg) | `kanonkop/estate-pinotage` | 1位 | `555395b812c0` |
| [写真17](https://cdn.shopify.com/s/files/1/0077/7568/2627/files/Kanonkop-range-1024x769.jpg) | `kanonkop/estate-cabernet-sauvignon` | 候補3件・正解なし | `f307e8f8f7d2` |
| [写真18](https://vinodelice.com/cdn/shop/files/KanonkopKadettePinotage2022_48785b7c-e36b-4987-8464-c5dd4ef60975.webp?v=1754456698) | 未収録 | 候補0件 | `3eb5c61777b3` |
| [写真19](https://www.jamessuckling.com/shared/uploads/migrate/images/Torbreck.JPG) | `torbreck/runrig` | 1位 | `90595e3bc1c2` |
| [写真20](https://www.jamessuckling.com/shared/uploads/migrate/images/Torbreck.JPG) | `torbreck/the-struie` | 1位 | `c77434922c30` |
| [写真21](https://www.jamessuckling.com/shared/uploads/migrate/images/Torbreck.JPG) | `torbreck/descendant` | 1位 | `0a4b04979c7b` |
| [写真22](https://www.jamessuckling.com/shared/uploads/migrate/images/Torbreck.JPG) | `torbreck/the-factor` | 1位 | `9192172f9ad6` |
| [写真23](https://www.jamessuckling.com/shared/uploads/migrate/images/Torbreck.JPG) | `torbreck/the-gask` | 候補0件・正解なし | `ea217a8e6f6b` |
| [写真24](https://torbreck.com/cdn/shop/articles/IMG_0235.png?v=1769058170&width=2048) | `torbreck/the-laird` | 1位 | `ce747b1ef93d` |
| [写真25](https://lugaresysabores.com/webfiles/lugaresysabores/novedades/11582/1_1000x1000.jpg) | `zuccardi-valle-de-uco/finca-piedra-infinita-gravascal` | 1位 | `c74e98974833` |
| [写真26](https://cdn.sanity.io/images/h7fg0cr3/production/23cb4e7294ddd730f75bce539bca45e20fc80dc8-1553x1142.jpg) | `zuccardi-valle-de-uco/finca-piedra-infinita` | 1位 | `70bc8117191a` |
| [写真27](https://cdn.sanity.io/images/h7fg0cr3/production/23cb4e7294ddd730f75bce539bca45e20fc80dc8-1553x1142.jpg) | `zuccardi-valle-de-uco/finca-las-cerrilladas` | 1位 | `fc31ba3d11ff` |
| [写真28](https://cdn.sanity.io/images/h7fg0cr3/production/23cb4e7294ddd730f75bce539bca45e20fc80dc8-1553x1142.jpg) | 未収録 | 候補0件 | `7b3ad35f54d8` |


## 代表画像の保管

追加100銘柄を背景透過PNGに統一した。保存先は既存の非公開Supabase Storageバケット `catalog-image-drafts` の `catalog-400-v1/`。画像100枚を読み戻し、SHA-256が元のPNGと一致することを確認した。公開URLと匿名資格情報からの読み出しは全画像で拒否された。画像の出典とStorageパスは[画像一覧](catalog-expansion-400-images.json)に記録した。本番DBへの取り込みとアプリ配信は未実施。
