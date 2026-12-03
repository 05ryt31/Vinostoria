# 616銘柄版の照合 QA

[Issue #119](https://github.com/05ryt31/Vinostoria/issues/119) で、北海道、ロワール、ドウロにそれぞれ2生産者・2銘柄を追加した。

| 産地 | 今回追加した生産者 | 取り込み後の銘柄数 | 取り込み後の生産者数 |
| --- | --- | ---: | ---: |
| 北海道 | キャメルファームワイナリー、富良野市ぶどう果樹研究所 | 6 | 3 |
| ロワール | ドメーヌ・ランドロン、ドメーヌ・ヴィニョー・シュヴロー | 7 | 3 |
| ドウロ | カルム、キンタ・ド・ヴァラード | 9 | 3 |

## 取り込み

- 610銘柄版から更新し、既存610銘柄のIDを維持した。同じデータを再取り込みして計616銘柄、地方実績20種を確認した。
- 実物写真のヴーヴレと輸入元の公式画像を照合し、表ラベルの別表記「Vigneau Sélection」を追加した。ヴァラードは旧ラベルの写真で白を区別する語が読めず、正解候補が出なかった。
- 取り込み後の地域実績18件、Edge Functionの型検査・lint・15テストが通過した。

## 実物ラベル照合

公式の商品画像とは別に、公開記事の実物写真からApple Visionで文字を読み取り、追加前後で同じ文字列を使った。正解のある写真3件のうち、追加版は上位3候補に2件、1位に2件。未収録の対照写真2件を含めて誤確定は0件だった。対照のうち1件に候補が出た。追加銘柄の登録済み別表記を文字入力すると6/6件が上位3候補に入った。

| 写真 | 追加前 | 追加後 | OCR入力のSHA-256 |
| --- | --- | --- | --- |
| [furano](https://mognavi.jp/assessment/10827248) | 候補なし | 1位 | `830de8c36dce6b3fcac25767710c42948eee69bc321b62edc04010e14a7dacda` |
| [vouvray](https://ameblo.jp/yukigalardi/entry-12777724021.html) | 候補なし | 1位 | `f1c77744c65531e85b3dd9ff3dfdd471d9e870919ba6ec4e4b04ebab6f6bc30d` |
| [vallado](https://zdegustowany.com/2017/12/04/quinta-do-vallado-300-historii/) | 候補なし | 候補なし | `7d89b879e2ad2c3ee8a765e86bebf1b20be53ab2e4c6f2a78382682a0b3720d4` |
| [furano-orika](https://mognavi.jp/assessment/10827248) | 候補なし | 候補なし | `340e043f73114bf0039fa736e2b2e671e976629275ef0e626c70b9b1674f2976` |
| [vallado-reserva](https://wineanorak.com/2026/05/09/valldo-impressive-douro-wines-including-some-great-value-options/) | 正解なし | 正解なし | `6c245511603f5213fc38e04f6d7fb06938afc74a12150f385076df441370535e` |

## ボトル画像

ボトルのみの透過PNGを6枚用意し、非公開のSupabase Storage `catalog-image-drafts/catalog-region-diversity-v1/` に保存した。全件の読み戻しでSHA-256の一致を確認し、公開URLと匿名資格情報による読み出しは拒否された。 [画像一覧](catalog-expansion-616-images.json)

本番DBへの取り込みと実機確認は未実施。
