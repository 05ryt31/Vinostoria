# LWINを使った銘柄照合の検証

[Issue #125](https://github.com/05ryt31/Vinostoria/issues/125) の初回検証。LWIN-7はヴィンテージに共通する銘柄IDとして、Vinostoriaの銘柄に紐づける。

## 候補の出し方

Liv-exから取得したExcelを、Python 3とopenpyxlで読み取る。報告には有効なワインのLWIN-7、表示名、産地、小産地、格付けが含まれる。

```sh
python3 scripts/lwin_candidates.py ~/Downloads/LWINdatabase.xlsx > lwin-candidates.json
python3 -m unittest discover -s scripts -p 'test_lwin_candidates.py'
```

616銘柄版を比較する場合は、#120の `supabase/functions/install-mvp-catalog` ディレクトリを `--catalog-dir` に渡す。国、色、スパークリング区分を合わせ、生産者名・銘柄名を照合する。生産者名の肩書き、別欄にある産地、銘柄名の先頭に角括弧で記載されたブランド名も照合に使う。

2026-12-02版のExcelでは、有効な米国ワイン34,456行の国名が `United States` だった。候補抽出はこの表記のほか、`United States of America`、`US`、`USA` を同じ国として扱う。国名の照合は表記全体が一致する場合に限る。 [国連統計部の国名・国コード一覧](https://unstats.un.org/unsd/methodology/m49/overview/)

616銘柄版では163件が1候補、1件が3候補、452件が候補なしだった。たとえばトリンバックの「アルザス リースリング」には特級畑の銘柄が候補に出た。候補が1件でも、公開されている生産者・輸入元の資料で銘柄と版を確認してから登録する。

## 登録と出典

既存のカタログ登録で、照合済みの銘柄に `lwin.id` と `lwin.snapshotDate` を入れる。IDは銘柄単位で一意。同じIDを別の銘柄に付ける、既存のIDを差し替える、同じ取り込みで1銘柄に別々のIDを指定する場合は、取り込み全体を取り消す。ヴィンテージ違いは同じ銘柄IDを共有する。

既存11銘柄にIDを付け、日本で扱いのある5銘柄を追加する。新規銘柄の産地・品種・ラベル表記は、カタログの各銘柄に記載した一次資料で確認した。

| 追加銘柄 | LWIN-7 | 国内での取扱資料 |
| --- | --- | --- |
| フロンテラ メルロー | `1281293` | [メルシャンのフロンテラ一覧](https://www.kirin.co.jp/alcohol/wine/cyt/wines/frontera/lineup/) |
| フロンテラ シャルドネ | `1598892` | [メルシャンの商品資料](https://www.kirin.co.jp/alcohol/wine/cyt/wines/frontera/lineup/chardonnay/) |
| フロンテラ ピノ・ノワール | `2991519` | [メルシャンの国内販売資料](https://www.kirinholdings.com/jp/newsroom/release/2019/0121_04.html) |
| ［イエローテイル］ソーヴィニヨン・ブラン | `2068095` | [サッポロビールの商品資料](https://www.sapporobeer.jp/wine/yellowtail/sb/) |
| マルティーニ アスティ・スプマンテ | `1985029` | [バカルディ ジャパンの商品資料](https://www.bacardijapan.jp/products/items/martini-asti-spumante/) |

LWIN-7の出典はLiv-ex Ltdの [LWIN Database](https://www.liv-ex.com/lwin/) 2026-12-02版。[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) に従い、一部のIDを抽出してVinostoriaの銘柄IDと対応付けた。Excel原本のSHA-256は `35524be92518e557f334a3a968aac738779ba3ea21e982220958a243c2cb1808`。

## 取り込みと実機での照合

専用のローカルSupabaseに616銘柄版を入れ、同じEdge Functionから621銘柄版を2回取り込んだ。既存616銘柄のIDはすべて維持された。再取り込み後も銘柄621件、出典付きプロフィール621件、LWINリンク16件、ラベル別表記785件で一致した。認証情報なしの取り込みはHTTP 401を返した。マイグレーション適用直後のDBテスト407件、DB lint、Edge Functionの型検査とlintと単体テスト15件、候補抽出のPythonテスト7件が通過した。

公開レビューなどの実物ラベル53件をiPhone 15（iOS 27.2.1）上のApple Visionで読み取った。アプリの写真準備と文字認識を実機のXCTestで呼び出し、同じ文字列を追加前後のSupabase照合RPCへ渡した。アプリと同じ条件で自動確定を判定した。

| ラベル | 件数 | 上位3件に正解が入った件数 | 1位が正解だった件数 |
| --- | ---: | ---: | ---: |
| 今回追加した銘柄 | 9 | 0 → 8 | 0 → 8 |
| 既存銘柄 | 34 | 13 → 13 | 10 → 10 |
| カタログ未収録の対照 | 10 | 対象外 | 対象外 |

既存34件の候補順はすべて一致した。未収録10件のうち4件には候補が出た。全53件で、追加前後とも誤った自動確定は0件。自動確定の条件を満たした写真も0件だった。

アスティの1件は「ASTI」を「ASTL」と読み取って正解が出なかった。イエローテイルのソーヴィニヨン・ブランは独立した実物写真を確保できず、登録済みのラベル別表記を直接渡して1位を確認した。追加5銘柄とも、この文字列での照合は1位だった。

写真ごとの出典、テストに渡したJPEGのハッシュ、実機OCR結果のハッシュ、候補順を [照合結果](catalog-lwin-pilot-scan.json) に記録した。iPhoneのカメラでの撮影と保存画面の操作は、この実機テストに含まれない。
