# 610銘柄版の照合 QA

[Issue #117](https://github.com/05ryt31/Vinostoria/issues/117) で、シャンパーニュとウィラメット・ヴァレーをそれぞれ5生産者から1銘柄ずつ追加した。シャンパーニュ5銘柄は、白4とロゼ1のスパークリングで、いずれもノンヴィンテージとして登録した。ウィラメットは「アメリカ → オレゴン → ウィラメット・ヴァレー」の階層で登録した。

フォリジャーは、輸入元の2021年テクニカルシートでキュヴェの産地・品種・スタイルを確認した。照合カタログには年を指定せず登録する。 [オルカ・インターナショナルの資料](https://www.orca-international.com/client/orca/ckfinder/files/ScenicRoot/Forager_PinotNoirWillamateValley_2021.pdf)

## 取り込みと実績

- 600銘柄版から更新し、600件の既存銘柄IDと公開済み17ストーリーを維持した。再取り込みでも登録結果は同じで、計610銘柄。
- 取り込み前に公開されていた地方実績は18種。出典付きの各5銘柄を取り込むと No.45 と No.56 が公開され、20種すべてに対象銘柄が揃った。
- モエ アンペリアルの新規記録でフランスとシャンパーニュ、ドメーヌ・ドルーアン・オレゴンの新規記録でアメリカとウィラメットの実績を取得した。
- DBテスト394件、DB lint、取り込み後の地域実績テスト18件が通過した。

## 実物ラベル照合

公式の商品画像とは別に、公開記事の実物写真からApple Visionで文字を読み取り、追加前後で同じ文字列を使った。正解のある写真5件のうち、追加版は上位3候補に5件、1位に4件。未収録の対照写真2件を含めて誤確定は0件だった。対照のうち1件に候補が出た。追加銘柄の登録済み別表記を文字入力すると10/10件が上位3候補に入った。

| 写真 | 追加前 | 追加後 | OCR入力のSHA-256 |
| --- | --- | --- | --- |
| [forager](https://taurasista.blog.fc2.com/blog-entry-1177.html) | 候補なし | 1位 | `c469a7e9949dfbe8b5b77eaa1c1e4165478f4ba0a6621695ee2c2481323d6525` |
| [drouhin](https://redredwine.blog.jp/archives/25604899.html) | 候補なし | 1位 | `4faa19da34e215b1a46af7ffa7315a9549016d287282dcc9d5d972af07b5e3bb` |
| [veuve](https://moukan1972.blog.fc2.com/blog-entry-1195.html) | 正解なし | 1位 | `78d8aa8d46599d12091d2f20febf919d63ac62bdc00a5f024912a53137ce3548` |
| [moet](https://photoryoku.com/ryouri-satuei/post-6993/) | 正解なし | 2位 | `3706ee9ece35407667a4fbba891a9e91557773ad518a236c4872f0e77774013d` |
| [bollinger](https://photoryoku.com/ryouri-satuei/post-6993/) | 候補なし | 1位 | `68a4e5b8e47c0940e1966cf60459ee7f056329d48e5d91462cbf5a894f00ba54` |
| [nocturne](https://photoryoku.com/ryouri-satuei/post-6993/) | 候補なし | 正解なし | `43a8724fd9b9e862bd88700efbc97468e9a6d3c63fb133c63ad968f1bc5ace94` |
| [laurene](https://mamawine.blog.jp/archives/1027772562.html) | 候補なし | 候補なし | `16b9b1b58d1bc5374cf9a7a7028a62ea2f4a88e888eb48be0cfeb39a50e4536e` |

## ボトル画像

ボトルのみの透過PNGを10枚用意し、非公開のSupabase Storage `catalog-image-drafts/catalog-20-regions-v1/` に保存した。全件の読み戻しでSHA-256の一致を確認し、公開URLと匿名資格情報による読み出しは拒否された。 [画像一覧](catalog-expansion-610-images.json)

ヴーヴ・クリコ イエローラベルの現行画像は 96 × 357 px。生産者の公式商品ページにあるボトル単体の写真を高解像度版の候補とし、アプリへの掲載と切り抜き加工の許諾を確認してから採否を決める。 [公式商品ページ](https://www.veuveclicquot.com/en-gb/veuve-clicquot-new-look-yellow-label-2023-11003681.html) · [利用条件](https://www.veuveclicquot.com/en-int/termsandconditions.html)

本番DBへの取り込みと実機確認は未実施。
