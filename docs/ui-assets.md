# 同梱UI画像の運用ルール

`Vinostoria/Assets.xcassets` に同梱する写真、イラスト、ロゴ、線画、地図画像、実績バッジに適用する。利用者が撮って Supabase Storage に保存するボトル写真や、配信するカタログ画像は対象外。

## 運用ルール

| 項目 | ルール | 理由 | 例外の扱い |
| --- | --- | --- | --- |
| 形式 | 写真はJPEGを標準とし、PNGでは入れない（2026-12-03 決定）。透過が必要なロゴ・アイコンはPNG、線画・地図・単色図形はSVGにし、Xcodeでベクター保持（拡大しても輪郭を保つ設定）を有効にする。 | 写真の容量を抑え、透過や図形の輪郭を保つ。 | HEICは採用理由と表示確認結果をPRに書く。写真風の装飾イラストはJPEG、透過が必要なラスターバッジはPNGを使える。 |
| 容量 | 画像ファイルの容量を[容量上限](#容量上限)に収める。 | ダウンロードとアプリ更新時の負担を抑える。 | 超過が必要な場合は、対象、超過理由、軽量化の代案をPRに書く。継続的な例外は承認後に文書とチェックに反映する。 |
| 解像度 | 画像の画素数は最大表示サイズの3倍（@3x）まで。全幅写真の長辺は1,600 px以内とし、表示に必要な画素数が足りない画像は拡大しない（2026-12-03 決定）。 | 余分な画素を省き、拡大によるぼやけを防ぐ。 [PR #96](https://github.com/05ryt31/Vinostoria/pull/96) | 必要な画素が足りないときは表示を小さくするか、解像度の高い原版を探す。OS指定のアプリアイコンとSVGは、それぞれ指定サイズとベクター保持を使う。 |
| スケール | 写真は単一スケールでよい。ラスター（ピクセル画像）のロゴ・アイコンは@2xと@3xを用意するか、SVGにする。 | 端末の画面密度に合う輪郭で表示する。 | Xcodeの `.appiconset` はOS用の設定に従う。既存画像の移行は [#128](https://github.com/05ryt31/Vinostoria/issues/128) で行う。 |
| 外観 | ダーク固定の画面では1版でよい。システムの外観に追従する画面では、`Wordmark` のようにライト版とダーク版を用意する。 | 外観ごとに画像のコントラストを保つ。 | 両方の外観で同じ画像が読める場合は、確認結果をPRに書いて共用できる。 |
| 命名 | 画像セット（`.imageset` フォルダ）は単語の先頭を大文字にするパスカルケースにし、`Onboarding`、`Map`、`Achievement` などの用途を先頭に付ける。中の画像名は `Artwork.<拡張子>` とする。 | 用途とファイルの対応を探しやすくする。 | 同じセットに複数版があれば `Artwork-Dark.png` や `Artwork@3x.png` のように区別する。 `.appiconset` は既存の名前を使う。 |
| 出典と権利 | 支給写真は撮影者・撮影地・利用許諾、Figma由来はファイルと `node-id`（素材の識別番号）、生成画像は生成ツール名を一覧に記録する。出典と掲載可否を確認できる素材だけを追加する。 | 公開時の確認と素材の再取得に使える。 | 既存素材の不明な項目は「未確認」と記録し、[#128](https://github.com/05ryt31/Vinostoria/issues/128) で根拠を確認する。 |
| 文字 | ボタン名や説明などのUI文言はSwiftUIのテキストにする。 | 翻訳でき、VoiceOver（画面の読み上げ）でも伝わる。 | ブランドのワードマークやロゴ自体の文字は画像に含めてよい。 |
| アクセシビリティ | 装飾画像には `.accessibilityHidden(true)`、画像自体が意味を伝える場合は `.accessibilityLabel` を付ける。装飾か意味かを一覧に記録する。 | 重複した読み上げを防ぎ、必要な内容を伝える。 | 画像の内容が隣のテキストで伝わる場合は装飾として扱う。OSが表示するアイコンはアプリ名で読み上げる。 |
| 写真の選定 | 実在する畑・造り手・ボトルを撮った写真を選ぶ。明るさや切り抜きの調整は、被写体の見え方を変えない範囲にする。 | 読み手が土地や造り手を正しく理解でき、画面全体のトーンも揃う。 | イラストは用途を明記する。既存の「AI生成画像のような見た目にしない」方針に沿う。 [AGENTS.md のUI要件](../AGENTS.md#ui-要件決定済み) |

### 容量上限

2026-12-03 決定。KBは1,000 B、MBは1,000,000 B。上限には指定値ちょうどを含む。

| 対象 | 上限 |
| --- | ---: |
| 写真およびJPEG・HEICの装飾イラスト (`photo`) | 300 KB |
| ロゴ・アイコンおよびその他の線画・地図画像 (`artwork`) | 100 KB |
| 実績バッジ (`badge`) | 150 KB |
| 全画像セットの画像ファイル合計 (`total`) | 15 MB |

iOSのCI（変更時の自動チェック）はこの表を読む。`AchievementBadge` で始まる画像セットをバッジ、残るJPEG・HEICを写真枠、残る画像をロゴ・アイコン枠として判定する。画像セットの設定ファイル `Contents.json`、OS用の `.appiconset`、ビルド後の配布ファイルは合計に含めない。

既存画像を修正する [#128](https://github.com/05ryt31/Vinostoria/issues/128) までは、PRのベースや `main` の更新前のコミットと比較する。上限超過の既存ファイルが同一か小さくなり、基準を超える合計容量が増えない場合は通過する。新規画像の上限超過、同じ重さでの差し替え、既存超過の増量は失敗する。容量を基準内に揃えた後は、個別と合計の上限を超える変更が失敗する。

リポジトリのルートで `python3 .github/scripts/check-ui-asset-sizes.py --base HEAD` を実行すると、未コミットの変更を現在のコミットと比較できる。ベースを省略すると、既存の超過分も含めて上限を検査する。

## 現在の画像一覧

2026-12-03 の棚卸しは [PR #110 のコミット `3ba8fab`](https://github.com/05ryt31/Vinostoria/commit/3ba8fab8a74b71dba3171e51a070d2c7631df1d0) を基準にした。通常の画像セット14件と実績バッジ63件は、画像ファイル78枚で **22,319,927 B**。実績バッジだけで **20,854,802 B**（約19.9 MiB）。元ファイルを測った数値で、配布アプリの容量は別に計測する。

「単一」は `universal`（端末共通）で1つのスケールを登録している状態。SVGの寸法は描画の基準範囲を表す。Figmaのリンクは確認できた素材レイヤーまたは画面を指す。「未確認」の権利・生成ツールは既存資料に記録が見つからなかった項目。対応欄の作業は [#128](https://github.com/05ryt31/Vinostoria/issues/128) で管理する。

### 写真・ロゴ・イラスト・地図

| 画像セット名 | 用途・表示箇所 | 形式 | 画素数・寸法 | 容量（B） | スケール | 外観版 | 出典 | 装飾か意味か | 対応 |
| --- | --- | --- | --- | ---: | --- | --- | --- | --- | --- |
| `BurgundyMap` | 世界地図のブルゴーニュ詳細の背景 | SVG・ベクター保持 | 345 × 224 | 15,048 | 単一 | 共通 | [Figma 78:1769](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=78-1769) | 装飾。産地の名前はピンと一覧で伝える | 地図用途を接頭辞にし、両方の外観で共用を確認 |
| `CaliforniaMap` | 世界地図のカリフォルニア詳細の背景 | SVG・ベクター保持 | 345 × 224 | 3,749 | 単一 | 共通 | Natural Earthの州境界。 [Figma 78:2279](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=78-2279) | 装飾。産地の名前はピンと一覧で伝える | 地図用途を接頭辞にし、両方の外観で共用を確認 |
| `OnboardingCollection` | 初回案内「コレクションを育てる」 | JPEG | 258 × 184 | 16,636 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1846](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1846) | 装飾 | @3xで拡大する。原版・表示幅と出典詳細を確認 |
| `OnboardingLand` | 初回案内「背景を知る」 | JPEG | 258 × 184 | 20,803 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1829](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1829) | 装飾 | @3xで拡大する。原版・表示幅と出典詳細を確認 |
| `OnboardingLogo` | 初回案内「ようこそ」の紋章 | PNG | 194 × 184 | 46,032 | 単一 | ダーク固定 | ブランドの紋章。 [Figma 107:1806](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1806) | 装飾。下のワードマークでブランド名を伝える | @2x・@3xまたはSVG |
| `OnboardingMap` | 初回案内「世界を広げる」 | JPEG | 258 × 184 | 18,574 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1837](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1837) | 装飾 | @3xで拡大する。原版・表示幅と出典詳細を確認 |
| `OnboardingScan` | 初回案内「ラベルを読み取る」 | JPEG | 258 × 184 | 15,419 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1821](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1821) | 装飾 | @3xで拡大する。原版・表示幅と出典詳細を確認 |
| `OnboardingStart` | 初回案内「最初の1本を見つける」 | JPEG | 837 × 520 | 137,778 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1863](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1863) | 装飾 | 素材の来歴と許諾を確認 |
| `OnboardingVineyard` | 初回案内「あなたとワインの物語」の背景 | JPEG | 2,172 × 724 | 476,343 | 単一 | ダーク固定 | 支給素材。資料上の撮影地はトスカーナ。撮影者、実際の撮影地、許諾は未確認。 [Figma 181:4085](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=181-4085) | 装飾 | PR #110でPNGからJPEGへ変更済み。容量と長辺を基準内に収め、出典の未確認項目を確認 |
| `OnboardingWelcome` | 初回案内「ようこそ」のぶどう畑 | JPEG | 870 × 754 | 290,895 | 単一 | ダーク固定 | 支給イラスト。 [Figma 107:1804](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1804) | 装飾 | 全幅の@3xで拡大する。原版・表示幅と出典詳細を確認 |
| `OnboardingWordmark` | 初回案内「ようこそ」のブランド名 | PNG | 834 × 106 | 70,168 | 単一 | ダーク固定 | ブランドのワードマーク。 [Figma 107:1805](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=107-1805) | 意味。読み上げ名「Vinostoria」 | 最大表示幅に合わせた@2x・@3xまたはSVG |
| `Storybook` | ホーム上部の絵とデザイン部品のプレビュー | JPEG | 750 × 1,000 | 190,121 | 単一 | 共通 | ブランドのキービジュアル。 [元画像](../brand/key-visual-storybook-vineyard.png) | ホームでは装飾 | ホーム用途を接頭辞にする。内部ファイル名、両方の外観での見え方、大きな文字サイズでの拡大を確認 |
| `WineryLoading` | スキャン後の銘柄照合とストーリー読み込み | SVG・ベクター保持 | 196.16 × 93.16 | 1,626 | 単一 | ダーク固定 | ワイナリーの線画。 [Figma 85:1962](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=85-1962) | 装飾。状態は画面の見出しで伝える | 用途を接頭辞にする |
| `Wordmark` | ホームと初回案内2〜4画面目のブランド名 | PNG | 両版とも1,200 × 255 | ライト60,470、ダーク101,463 | 両版とも単一 | ライト・ダーク | ブランドのワードマーク。 [元画像](../brand/wordmark-vinostoria.png) | 意味。読み上げ名「Vinostoria」 | ダーク版の容量、最大表示幅に合わせた@2x・@3xまたはSVG、セット名と内部ファイル名を見直す |
| `AppIcon.appiconset` | OSのホーム画面のアプリアイコン | PNG | 1,024 × 1,024 | 676,721 | 単一 | 共通 | ブランドアイコン。 [元画像](../brand/icon-vinostoria.png) | 意味。OSがアプリ名「Vinostoria」を伝える | OS用の別枠 |

### 実績バッジ

実績一覧、詳細、取得時に表示する。名前と条件はSwiftUIのテキストで伝えるため、画像は装飾として読み上げから除外する。PNGは透過付きで、最大表示は国別の詳細で152 pt、基本・地方別の詳細で198 pt。ソースの全63枚が個別上限を超えている。輪郭と透過を保って軽量化し、表示サイズを確認する。 [先行の圧縮検討 #74](https://github.com/05ryt31/Vinostoria/issues/74) · [対応 #128](https://github.com/05ryt31/Vinostoria/issues/128)

No.01〜26は[Figmaの支給素材](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-13)と[支給記録 #18](https://github.com/05ryt31/Vinostoria/issues/18)で確認した。No.27〜63は[収録PR #109](https://github.com/05ryt31/Vinostoria/pull/109)と[Figmaの実績画面](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=160-1848)で確認した。全体の制作元・生成ツール・利用許諾の詳細は未確認。

| 画像セット名 | 用途・表示箇所 | 形式 | 画素数 | 容量（B） | スケール | 外観版 | 出典 | 装飾か意味か | 対応 |
| --- | --- | --- | --- | ---: | --- | --- | --- | --- | --- |
| `AchievementBadge1` | 基本実績「最初の一本」 | PNG | 456 × 456 | 266,868 | 単一 | 共通 | 支給 [Figma 61:15](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-15) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge2` | 基本実績「物語のはじまり」 | PNG | 456 × 456 | 301,960 | 単一 | 共通 | 支給 [Figma 61:16](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-16) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge3` | 基本実績「三つの出会い」 | PNG | 456 × 456 | 274,807 | 単一 | 共通 | 支給 [Figma 61:17](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-17) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge4` | 基本実績「ワインの書架」 | PNG | 456 × 456 | 271,614 | 単一 | 共通 | 支給 [Figma 61:18](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-18) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge5` | 基本実績「記憶のセラー」 | PNG | 456 × 456 | 314,059 | 単一 | 共通 | 支給 [Figma 61:19](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-19) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge6` | 基本実績「最初の産地」 | PNG | 456 × 456 | 298,759 | 単一 | 共通 | 支給 [Figma 61:20](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-20) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge7` | 基本実績「三つの風景」 | PNG | 456 × 456 | 320,495 | 単一 | 共通 | 支給 [Figma 61:22](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-22) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge8` | 基本実績「土地をめぐる旅」 | PNG | 456 × 456 | 310,478 | 単一 | 共通 | 支給 [Figma 61:23](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-23) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge9` | 基本実績「国境を越えて」 | PNG | 456 × 456 | 306,097 | 単一 | 共通 | 支給 [Figma 61:24](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-24) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge10` | 基本実績「世界を彩る旅人」 | PNG | 456 × 456 | 345,439 | 単一 | 共通 | 支給 [Figma 61:25](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-25) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge11` | 基本実績「葡萄との出会い」 | PNG | 456 × 456 | 298,818 | 単一 | 共通 | 支給 [Figma 61:26](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-26) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge12` | 基本実績「三つの個性」 | PNG | 456 × 456 | 308,687 | 単一 | 共通 | 支給 [Figma 61:27](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-27) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge13` | 基本実績「品種の探求者」 | PNG | 456 × 456 | 302,394 | 単一 | 共通 | 支給 [Figma 61:29](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-29) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge14` | 基本実績「三色の表情」 | PNG | 456 × 456 | 319,680 | 単一 | 共通 | 支給 [Figma 61:30](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-30) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge15` | 基本実績「一口の余韻」 | PNG | 456 × 456 | 295,457 | 単一 | 共通 | 支給 [Figma 61:31](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-31) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge16` | 基本実績「物語をたどって」 | PNG | 456 × 456 | 313,493 | 単一 | 共通 | 支給 [Figma 61:32](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-32) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge17` | 基本実績「時を味わう」 | PNG | 456 × 456 | 360,526 | 単一 | 共通 | 支給 [Figma 61:33](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-33) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge18` | 基本実績「物語の収集家」 | PNG | 456 × 456 | 333,891 | 単一 | 共通 | 支給 [Figma 61:34](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=61-34) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge19` | 国別実績「フランスへの旅」 | PNG | 456 × 456 | 311,521 | 単一 | 共通 | 支給 [Figma 64:1504](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1504) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge20` | 国別実績「イタリアへの旅」 | PNG | 456 × 456 | 323,860 | 単一 | 共通 | 支給 [Figma 64:1505](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1505) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge21` | 国別実績「スペインへの旅」 | PNG | 456 × 456 | 327,682 | 単一 | 共通 | 支給 [Figma 64:1506](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1506) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge22` | 国別実績「チリへの旅」 | PNG | 456 × 456 | 326,638 | 単一 | 共通 | 支給 [Figma 64:1507](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1507) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge23` | 国別実績「アメリカへの旅」 | PNG | 456 × 456 | 322,544 | 単一 | 共通 | 支給 [Figma 64:1508](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1508) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge24` | 国別実績「ドイツへの旅」 | PNG | 456 × 456 | 315,042 | 単一 | 共通 | 支給 [Figma 64:1509](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1509) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge25` | 国別実績「オーストラリアへの旅」 | PNG | 456 × 456 | 326,429 | 単一 | 共通 | 支給 [Figma 64:1511](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1511) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge26` | 国別実績「アルゼンチンへの旅」 | PNG | 456 × 456 | 327,831 | 単一 | 共通 | 支給 [Figma 64:1512](https://www.figma.com/design/VFBpwtJzPQLBqZlrZmyusu/Vinostoria?node-id=64-1512) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge27` | 国別実績「日本への旅」 | PNG | 456 × 456 | 322,493 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge28` | 国別実績「ニュージーランドへの旅」 | PNG | 456 × 456 | 328,554 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge29` | 国別実績「ポルトガルへの旅」 | PNG | 456 × 456 | 322,014 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge30` | 国別実績「南アフリカへの旅」 | PNG | 456 × 456 | 326,838 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge31` | 国別実績「オーストリアへの旅」（公開保留） | PNG | 456 × 456 | 324,691 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge32` | 国別実績「ギリシャへの旅」（公開保留） | PNG | 456 × 456 | 319,765 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge33` | 国別実績「ジョージアへの旅」（公開保留） | PNG | 456 × 456 | 324,950 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge34` | 国別実績「ハンガリーへの旅」（公開保留） | PNG | 456 × 456 | 318,653 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge35` | 国別実績「カナダへの旅」（公開保留） | PNG | 456 × 456 | 327,610 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge36` | 国別実績「中国への旅」（公開保留） | PNG | 456 × 456 | 324,533 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge37` | 国別実績「ウルグアイへの旅」（公開保留） | PNG | 456 × 456 | 327,295 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge38` | 国別実績「スイスへの旅」（公開保留） | PNG | 456 × 456 | 319,981 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge39` | 国別実績「クロアチアへの旅」（公開保留） | PNG | 456 × 456 | 330,547 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge40` | 国別実績「ルーマニアへの旅」（公開保留） | PNG | 456 × 456 | 319,497 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge41` | 国別実績「モルドバへの旅」（公開保留） | PNG | 456 × 456 | 322,484 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge42` | 国別実績「ブルガリアへの旅」（公開保留） | PNG | 456 × 456 | 316,783 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge43` | 国別実績「ブラジルへの旅」（公開保留） | PNG | 456 × 456 | 327,487 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、制作元・許諾確認 |
| `AchievementBadge44` | 地方別実績「ブルゴーニュの物語」 | PNG | 456 × 456 | 370,341 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge45` | 地方別実績「シャンパーニュの物語」（公開保留） | PNG | 456 × 456 | 354,147 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge46` | 地方別実績「ボルドーの物語」 | PNG | 456 × 456 | 352,579 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge47` | 地方別実績「アルザスの物語」 | PNG | 456 × 456 | 366,425 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge48` | 地方別実績「ロワールの物語」 | PNG | 456 × 456 | 358,326 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge49` | 地方別実績「ローヌの物語」 | PNG | 456 × 456 | 364,015 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge50` | 地方別実績「トスカーナの物語」 | PNG | 456 × 456 | 358,269 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge51` | 地方別実績「ピエモンテの物語」 | PNG | 456 × 456 | 363,253 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge52` | 地方別実績「ヴェネトの物語」 | PNG | 456 × 456 | 364,755 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge53` | 地方別実績「シチリアの物語」 | PNG | 456 × 456 | 362,882 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge54` | 地方別実績「ナパ・バレーの物語」（公開保留） | PNG | 456 × 456 | 364,133 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge55` | 地方別実績「ソノマの物語」（公開保留） | PNG | 456 × 456 | 363,573 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge56` | 地方別実績「ウィラメット・バレーの物語」（公開保留） | PNG | 456 × 456 | 344,530 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge57` | 地方別実績「山梨の物語」 | PNG | 456 × 456 | 362,947 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge58` | 地方別実績「長野の物語」 | PNG | 456 × 456 | 362,155 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge59` | 地方別実績「北海道の物語」 | PNG | 456 × 456 | 361,152 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge60` | 地方別実績「リオハの物語」 | PNG | 456 × 456 | 363,629 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge61` | 地方別実績「ドウロの物語」 | PNG | 456 × 456 | 360,084 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge62` | 地方別実績「メンドーサの物語」 | PNG | 456 × 456 | 363,550 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
| `AchievementBadge63` | 地方別実績「マールボロの物語」 | PNG | 456 × 456 | 364,813 | 単一 | 共通 | 支給 [#109](https://github.com/05ryt31/Vinostoria/pull/109) | 装飾 | 容量削減、最大表示の画素数と制作元・許諾確認 |
