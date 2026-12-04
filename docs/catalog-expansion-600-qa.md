# 600銘柄版の照合 QA

[Issue #113](https://github.com/05ryt31/Vinostoria/issues/113) で、国内輸入元が扱う58銘柄を追加した。通常の赤23・白23、スパークリングは白11・ロゼ1。選定時の輸入元希望小売価格は中央値1,350円で、58銘柄のうち47銘柄が1,200〜1,800円。1,100円のヒドゥン・パールや2,200円のカバのロゼも含めた。産地・品種・色の出典は銘柄ごとに記録した。 [輸入元の商品一覧](https://www.mottox.co.jp/catalog/wine/?sort_order=retail_price) · [ヒドゥン・パール](https://www.mottox.co.jp/catalog/wine/648400) · [モンサラ カバ ブルット ロゼ](https://www.mottox.co.jp/catalog/wine/616132)

## 取り込み

- 542銘柄版に続けて600銘柄版を実際の Edge Function から専用ローカル Supabase に取り込んだ。同じ600銘柄版を再適用しても、照合用銘柄600、出典付きプロフィール600、ラベル別表記743、公開済みストーリー17の件数は同じ。既存542銘柄のIDは維持され、銘柄の重複は0件。
- 追加分のスパークリング12銘柄と通常の赤・白46銘柄を色と別に登録し、出典に明記されたノンヴィンテージ11銘柄を収穫年不明と区別した。
- セレナのグラン・キュヴェ エクストラ・ドライは、モトックスの品番649907に2025年と2019年受賞のノンヴィンテージが併記されている。生産者も年付きのミッレジマートを掲載している。ラベルごとに年を確認するため、銘柄の取り込みではノンヴィンテージを指定しない。 [モトックスの商品情報](https://www.mottox.co.jp/catalog/wine/649907) · [2019年受賞一覧](https://www.sakuraaward.com/files/result/2019/en/2019_RESULTS_EN_ALL.pdf#page=53) · [生産者の製品情報](https://www.serena1881.it/en/our-wines/gran-cuvee-extra-dry-millesimato/)
- ドモード3銘柄の生産者名は、国内輸入元の「カンティーナ・エ・オレイフィーチョ・ソシアーレ」に揃えた。ドモードを扱う協同組合とイル・プーモを扱う San Marzano Vini S.p.A. は別の法人として登録されているため、生産者と銘柄のIDは保持した。 [ドモードの輸入元資料](https://www.mottox.co.jp/producer/winery/001609) · [協同組合のイタリア政府登録](https://www.sian.it/mrggRegistriPubb/mrgg010.do?cercaStabilimentiPubb=Cerca&ricStab.codProv=&ricStab.codiIcqrfStabProgLdes=64&ricStab.codiIcqrfStabProvLdes=TA) · [イル・プーモの輸入元資料](https://www.mottox.co.jp/producer/winery/001479) · [San Marzano Viniの法人情報](https://sanmarzano.wine/legals/informativa-clienti/)
- 初期状態のDBでテスト376件とDB lint、Edge Functionの型検査・lint・テスト15件が通過。600銘柄を取り込んだ後の地域バッジテスト17件も通過した。

## ラベル照合

商品データの整備に使ったボトル写真とは別に、試飲記事の実物写真を使用した。必要に応じてボトルの前面かラベルを切り出し、macOS の Apple Vision で読み取った同じテキストを542銘柄版と600銘柄版の照合に渡した。新しい実物写真7件のうち上位3候補に正解が出たのは2件（29%）で、2件とも1位だった。小さい文字や反射のあるラベルでは、生産者や品種を区別する語を拾えなかった。検証写真は公開記事から得たもので、iPhoneのカメラでの再撮影は未実施。

- 新規写真7件と未収録写真2件で誤った自動確定は0件。未収録の2件には候補が出たが、利用者が確定する前に記録は作られない。レセルバの写真に同シリーズの通常品は出なかった。
- 追加58銘柄の登録済み別表記を文字入力すると58件とも1位だった。前回の写真10件と未収録写真2件では候補と順位が同じだった。
- パタゴンの前面にある分かち書きにも対応した。通常版の「バルディビエソ ブリュット」には、その分かち書きが出たときの除外語を追加した。

| 実物写真 | 542銘柄版 | 600銘柄版 | OCR入力の SHA-256 |
| --- | --- | --- | --- |
| [aves](https://congiro.hatenablog.com/entry/2023/07/10/000000) | 候補なし | 候補なし | `948edaacf14dcda54931fa3fe4481e3c0bda831599b0423d40a1814ab9514441` |
| [lobetia-red](https://m43club.jp/blog-entry-3116.html) | 候補なし | 候補なし | `50d99b51ff4bdc6a11ed9f06875dbfaf64f826b7879de5444e6aedf853b23d61` |
| [lobetia-white](https://m43club.jp/blog-entry-3116.html) | 正解なし | 1位 | `d8b29cd3f4da1de6a15d92664b87cc4821008fd6e7e1567bca1eb834d035f3c4` |
| [claude](https://rakuzanrakusui.hatenablog.com/entry/2021/11/13/183101) | 候補なし | 候補なし | `2a78842ae36c4b6a16dd6604ad27a1ba2a4542fb9f4d16a6bd19dcd2c035afda` |
| [nero](https://moukan1972.blog.fc2.com/blog-entry-2645.html) | 候補なし | 候補なし | `479be66898e602be563680fd6e58384a92c65cebc53bf6a32fd68de9067f2574` |
| [accussi](https://himawine.hatenablog.com/entry/accussi) | 候補なし | 1位 | `162612189d95331e88f178c54da3e2d05aeae1a01a57df71b9f34f2b31ff76bc` |
| [santero-black](https://himawine.hatenablog.com/entry/santeroblackbrut) | 正解なし | 正解なし | `0eb1ec008738f98990b4c30dfda35c7f5609037bd34fd4bbfb3639b15bd03023` |
| [unlisted-reserva](https://ameblo.jp/hina-noir/entry-10911383681.html) | 正解なし | 正解なし | `ca20031f3d6baa3d9e602605ba0ad1c219f74ff07c60cd9169a99efde24d8a41` |
| [unlisted-veuve](https://blogger.googleusercontent.com/img/b/R29vZ2xl/AVvXsEikaxjEZp91mA6UAxBTjdKs_xjvXFNWD6aXfz_VK9WJSraaVUZyE1nzbskRupm9gNxaPe_-H-44SVoqHie-oxdPm-8Jn02somZrkBrcAL3b9nAUwzvwdZJ7PCqGHQ4jCy7a1Aeq-JJqTIkyN5nYDCm9-VBeJO0BuW8OQm1L7P0TCQBTibp276BRsMwG/s800/w197_veuveduvernay_brutrose_f.JPG) | 正解なし | 正解なし | `4aa6ac3a3e6a397ca01ef0e6bbef7554e5a40766624075b1ae51ac5e4e3ae4c3` |

## ボトル画像

全58枚をボトルのみの透過PNGにし、非公開の Supabase Storage `catalog-image-drafts/catalog-600-v1/` に保存した。全件を読み戻し、SHA-256の一致と公開URL・匿名資格情報でのアクセス拒否を確認した。 [画像の出典と保存先](catalog-expansion-600-images.json)

本番DBへの取り込みとアプリ配信は未実施。
