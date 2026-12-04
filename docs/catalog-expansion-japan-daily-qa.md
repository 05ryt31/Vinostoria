# 国内で買いやすい赤・白とスパークリングの照合 QA

[Issue #111](https://github.com/05ryt31/Vinostoria/issues/111) の42銘柄は、日本の店舗や輸入元での取扱いを確認して選んだ。赤15、白14、スパークリング13（白9、ロゼ3、赤1）で、既存分と合わせて542銘柄。ポエマのカバは取扱店で1,480〜1,628円。ヨセミテ・ロードのスペシャル・セレクション 赤は1,397円。レッドウッドとヨセミテ・ロードの通常ラインなど、手頃で店頭に並ぶワインも含めた。価格は選定時の参考で、カタログには保持しない。 [ポエマ](https://www.kaldi.co.jp/ec/pro/disp/1/8426998263753) · [ヨセミテ・ロード](https://7premium.jp/product/search/detail?id=7484) · [レッドウッド](https://www.kaldi.co.jp/ec/pro/disp/1/0081054614351)

各銘柄に産地・代表品種・色の出典を付けた。エル・パソの白は、生産者の正しい品種が記載されたボトル写真を使用した。ミルトン・パークの地域と生産者は輸入元資料でも照合した。 [Hammeken Cellars](https://hammekencellars.com/es/el-paso-del-lazo-verdejo-viura) · [Kysela](https://www.kysela.com/search-results/milton-park-shiraz.html)

## 取り込み

- 専用ローカル Supabase で Edge Function から500銘柄版を取り込んでから542銘柄版を適用した。542銘柄版を再取り込みした結果も同じで、既存500銘柄の ID はすべて保持された。生産者と銘柄の重複は0件、ラベル別表記は663件、公開済みストーリーは17版。
- `wine_cuvees.is_sparkling` に、スパークリング13銘柄、通常の赤・白29銘柄、未登録500銘柄が格納された。出典で確認できたノンヴィンテージは5銘柄。追加分の残り37銘柄は年未収録として扱う。
- DB テスト376件、DB lint、Edge Function の型検査・lint・テスト15件が通過。542銘柄を取り込んだ後に地域バッジのテスト17件も通過した。

## ラベル照合

商品データの整備に使った公式画像とは別に、試飲記事に掲載された実物の写真を使用した。必要に応じてボトルやラベル部分を切り出し、macOS の Apple Vision で読み取った同じテキストを500銘柄版と542銘柄版の候補照合に渡した。写真10件の初回結果は上位3候補に3件。公式ラベルにある「Poema + Extra Dry」の別表記を追加した後、同じ写真では4件（40%）が上位3候補に入り、4件とも1位だった。この10件の実機での再撮影はしていない。

- 実物写真10件と未収録の対照写真2件で誤った自動確定は0件。未収録の2件は候補0件。既存の正しい年が読めるルイ・ジャド1件は引き続き自動確定した。
- 追加42銘柄の別表記を文字で直接入力すると42件とも1位に出た。前回の写真24件と未収録対照4件は候補と順位が同じだった。
- 小さい文字や反射で、銘柄を区別する語が欠けたり別の文字として読まれたりした。たとえばバルカトリナの写真では色違いを区別する語が欠け、同名シリーズの別のボトルを候補に上げなかった。
- 同じ別表記を使う5組は、ギガルのエルミタージュ エクス・ヴォト、シャプティエのル・メアル、レ・グラニ、ラ・ベルナルディーヌ、ドルーアンのクロ・デ・ムーシュの赤と白。ギガルの共通の別表記に反対側の色を除外する条件を加えた。ローカルDBで文字を直接入力すると、5組とも共通表記だけなら赤白が候補に出て、Rouge または Blanc があれば該当する色のほうだけが同じ組の候補に出た。15入力で自動確定は0件。 [ギガルの赤](https://www.guigal.com/en/wine/ermitage-ex-voto-red/) · [ギガルの白](https://www.guigal.com/en/wine/ermitage-ex-voto-white/)

| 実物写真 | 500銘柄版 | 542銘柄版 | OCR入力の SHA-256 |
| --- | --- | --- | --- |
| [redwood-cab](https://himawine.hatenablog.com/entry/redwoodcs) | 正解なし | 1位 | `afa460fdf804b8b2b1ea75600365fb954b61b0b89f798e4e3d967014ac489d68` |
| [redwood-chardonnay](https://1coin-wine.com/redwood-ch/) | 正解なし | 1位 | `5a5444ab970dabf658270ecc9da1226b739a2416a4814f8ebf08658bea7ec71c` |
| [valcatrina-red](https://ienomiwine.com/valcatrina_tinto_red/) | 候補なし | 候補なし | `f42363bb9c6b5b2cd32b33ec487d861b75bde16041e26fa4f6edd5a0d51b3023` |
| [yosemite-cab](https://ameblo.jp/tubird/entry-12337642777.html) | 正解なし | 1位 | `3f5eee847095e3931e928d01d7b57ea4332ad29105fc540ac09d69a7f8b65692` |
| [yosemite-chardonnay](https://ameblo.jp/chmontrose/entry-12426692429.html) | 正解なし | 1位 | `d3dcfb537c7bcbbfd9660163346ea33c12da20361e8c5e1bc67c7e2d10aaedf1` |
| [poema-brut](https://meshi-wine.jp/recommend/kaldi-poema-review) | 候補なし | 1位 | `2eb5e00797650d24af31203d2a1369e1aa689468ef4e37967a035fa198dad3db` |
| [poema-extra-dry](https://meshi-wine.jp/recommend/kaldi-poema-review) | 候補なし | 1位 | `6b7c873af7bc53b1191a224f48f515596e587f6de803629db0e088c5eccd6af2` |
| [poema-nature](https://ameblo.jp/kumarisu20151005/entry-12276442217.html) | 候補なし | 1位 | `159bb9660c207aa016aba0f26f4fd4b89b20373a3442c645f48fea70e2baf7eb` |
| [valdivieso-brut](https://pointsite-wine.com/review-valdivieso-brut-nv) | 候補なし | 1位 | `c3d800e0ed7c9152df788e8e11ee4a0c42f6931f77cf03831e808a555163e063` |
| [freixenet-negro](https://ameblo.jp/fry2567/entry-12842272278.html) | 候補なし | 1位 | `90381a994c64dcf8d61323f0063f2bccb07206d5d34fb40da92b716b4f82ea92` |
| [unlisted-yosemite-sparkling](https://pointsite-wine.com/review-yosemite-road-sparkling) | 候補なし | 候補なし | `189ea49000e47f916d79646374a432a91f38518efaf0ae45d271fab70a71f149` |
| [unlisted-petaroso](https://ienomiwine.com/petaloso_sweet_white/) | 候補なし | 候補なし | `8d6d2de26ffd48ad1646ef5dda2ae286265dd17aa63955d98d610ad5dec3032f` |

## ボトル画像

42銘柄のボトルを背景透過PNGに揃え、Vinostoria の非公開 Supabase Storage の `catalog-image-drafts/catalog-japan-daily-v1/` に保存した。全42枚の読み戻しで SHA-256 の一致を確認し、公開URLと匿名資格情報では全件の読み出しが拒否された。 [画像の出典と保存先](catalog-expansion-japan-daily-images.json)

PRの変更はカタログ登録と照合まで。本番DBへの取り込みとアプリ配信は未実施。
