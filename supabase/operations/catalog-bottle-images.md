# 検証済みのカタログ画像を配信する

対象はカタログのボトル画像です。画像マニフェスト（`docs/catalog-expansion-*-images.json`）には、目視で検証した透過PNGの置き場所と検証値を記録します。撮影写真は利用者ごとに別のバケットで管理します。

下書きバケットの画像は `catalog-image-drafts/<バッチ>/<生産者slug>/<銘柄slug>.png` にあります。slug は銘柄や生産者を表す固定の文字列です。配信コマンドはその2つのslugから**配信先の** `wine_cuvees.id` を照合し、非公開の `catalog-images/<id>.png` にコピーします。データベースが発行するIDは環境ごとに異なります。

## バケットの準備

- 既存の下書きバッチは Supabase の Vinostoria プロジェクト（`ngbwvkvhenmbxztccrkx`）の `catalog-image-drafts` にあります。配信元プロジェクトは `VINOSTORIA_DRAFT_API_URL` で指定します。検証環境で作る場合も **Private** とし、`anon`・`authenticated` 向けの読み書きポリシーを作らず、運用用のサービスキーから操作します。配信コマンドは下書きバケットの非公開設定を確認します。
- 配信先バケットはマイグレーション `20261203133000` で作成します。既存バケットも、デプロイ担当が次のコマンドを実行すると Storage API 経由で **Private、1ファイル4,000,000 B、`image/png` のみ**に揃います。設定済みなら `unchanged` を返します。画像の登録・削除は発生しません。配信コマンドは設定差が残っている場合に停止します。

  ```sh
  deno run --allow-env=VINOSTORIA_TARGET_API_URL,VINOSTORIA_TARGET_SERVICE_KEY \
    --allow-net=target-project.supabase.co \
    supabase/operations/publish_catalog_bottle_images.ts --configure-target
  ```

## 事前確認と登録

1. 対象の銘柄を配信先のカタログに取り込み、配信用バケットのマイグレーションが適用済みであることを確認します。掲載と加工の利用条件を確認したバッチのマニフェストを選びます。本番への配信は [本番反映の手順](../../README.md#本番に反映する) に従います。
2. シェルに `VINOSTORIA_DRAFT_API_URL`、`VINOSTORIA_DRAFT_SERVICE_KEY`、`VINOSTORIA_TARGET_API_URL`、`VINOSTORIA_TARGET_SERVICE_KEY` を設定します。API URLはプロジェクトのURL、キーは運用用のsecret keyまたは従来の `service_role` キーです。入手元と配信先が同じプロジェクトであれば、それぞれに同じ接続情報を設定できます。キーをコマンドの引数、Git、作業ログに記録しないでください。
3. CIと同じ **Deno 2.9.8** を使い、リポジトリのルートからプレビューを実行します。例のホスト名とマニフェスト名を実際の値に置き換えます。

   ```sh
   manifest=docs/catalog-expansion-500-images.json
   deno run --allow-read="$manifest" \
     --allow-env=VINOSTORIA_DRAFT_API_URL,VINOSTORIA_DRAFT_SERVICE_KEY,VINOSTORIA_TARGET_API_URL,VINOSTORIA_TARGET_SERVICE_KEY \
     --allow-net=draft-project.supabase.co,target-project.supabase.co \
     supabase/operations/publish_catalog_bottle_images.ts "$manifest"
   ```

4. 結果の `targetObjectPath` と、登録予定の `upload`、配信先のSHA-256が一致した `unchanged` を確認します。すべて問題なければ、同じコマンドの末尾に `--apply` を追加して登録します。登録結果は `uploaded` です。

コマンドは書き込み前に全件の銘柄ID、PNGの画像情報、マニフェストに記録した容量・画素数・SHA-256（ファイルの照合値）を確認します。新規配信時はSHA-256を画像のメタデータにも保存します。事前確認は配信先のメタデータを照合し、SHA-256が保存されていない旧画像だけ本体を読み出します。`--apply` では、既存画像と配信直後の画像の実データからSHA-256を計算し、異なる画像が同じ配信先にあれば停止します。途中で通信が切れた場合は同じコマンドを再実行できます。

## D-I Wineの初回バッチを準備する

新しい画像を探すときはD-I Wineを優先します。同じ生産者・銘柄だと確認できた画像を、`di-wine-002` のような新しいバッチ名で下書きに登録します。既存の画像とマニフェストは下書きに残します。アプリでの掲載・加工の許諾を確認できた画像を配信します。

[初回バッチのマニフェスト](../../docs/catalog-di-wine-images.json)に記載した3枚を配信します。先に `install-mvp-catalog` で銘柄を取り込みます。マニフェストの各 `sourceUrl` にある透過PNGを取得し、再保存する前のファイルが `sha256` と一致することを確認します。各PNGを非公開の下書きバケットの `objectPath` に登録し、上の事前確認と登録を実行します。

公開APIで確認する項目は、切り抜きのURL（`imageCutoutUrl`）と権利情報（`rights`）です。アプリとカタログ取り込みはD-I WineのAPIを直接呼び出しません。銘柄名・生産者・産地・品種は、生産者資料で確認してカタログに登録します。 [運用の決定](../../docs/concept.md#データ設計の方針)

2026-12-04に、D-I Wineの開発者ページで次の表示を確認しました。 [D-I WineのAPIと利用条件](https://www.d-i.wine/developers)

> Open data under CC BY 4.0, credit “D-I Wine (d-i.wine)”

同日に対象の3件で、`rights.license` が `CC-BY-4.0`、`rights.attribution` が `D-I Wine (d-i.wine)` であることを確認しました。各レコードの `rights.producerText` に列挙された生産者の文章には別の条件があるため、取り込み対象外です。 [D-I Wineの公開商品API](https://www.d-i.wine/api/v1/products)

CC BY 4.0は、営利利用を含む掲載・再配布・加工を認めています。提供元、ライセンスへのリンク、改変の有無を示します。このバッチは提供されたPNGをそのまま配信し、マイページに提供元とライセンスへのリンク、切り抜き画像を提供時のまま掲載している旨を表示します。 [CC BY 4.0の条件](https://creativecommons.org/licenses/by/4.0/deed.ja)

マニフェストの `vintage` は写真に写る収穫年です。初回バッチの2024年の画像は他の年や年不明の記録にも表示する銘柄の代表写真です。実際のボトル写真と記録した年は記録詳細で見返せます。

## 掲載条件を記録する

小売店・輸入元・メーカーのサイトに掲載されている画像も、配信前にアプリでの掲載と背景の切り抜きの両方を確認します。管理担当は画像ごとの `files` 項目に `sha256` と `usagePermission` を記録します。`evidence` には画像に適用される利用規約URL、または運用担当が参照できる許諾記録の管理番号を記載します。`terms` には掲載先・期間・地域・クレジットなど該当する条件を記載し、非公開の契約書や担当者の個人情報はGitに入れません。

| `usagePermission` の項目 | 記録内容 |
| --- | --- |
| `rightsHolder`、`evidence`、`terms` | 権利者、確認根拠、条件 |
| `checkedOn` | 確認日（`YYYY-MM-DD`） |
| `appDisplayAllowed`、`cutoutAllowed` | アプリ掲載と切り抜きの許可をそれぞれ `true` で記録 |

既存マニフェストの出典情報は素材の取得元です。許諾根拠を確認できた画像だけのマニフェストで `--apply` します。確認記録が欠けた画像が含まれると配信前に停止します。

## 配信済み画像を差し替える

配信先にロック用のマイグレーション `20261204235000` を適用します。差し替え先の `catalog-images/<id>.png` をダウンロードし、`shasum -a 256` で現在のSHA-256を取得します。新しいバッチのマニフェストには、許諾を確認した同じ銘柄1件を入れます。

`manifest` にマニフェストのパスを、`current_sha256` に現在のSHA-256を設定します。[事前確認と登録](#事前確認と登録)と同じ接続先と環境変数で、検証環境から試します。

```sh
deno run --allow-read="$manifest" \
  --allow-env=VINOSTORIA_DRAFT_API_URL,VINOSTORIA_DRAFT_SERVICE_KEY,VINOSTORIA_TARGET_API_URL,VINOSTORIA_TARGET_SERVICE_KEY \
  --allow-net=draft-project.supabase.co,target-project.supabase.co \
  supabase/operations/publish_catalog_bottle_images.ts "$manifest" --replace "$current_sha256"
```

1. `replace` と表示されたら、銘柄と `previousSha256`、新しい `sha256`、`archiveObjectPath` を確認します。
2. 同じコマンドの末尾に `--apply` を加えます。コマンドは配信先の非公開バケット内に旧版を退避し、読み戻したSHA-256が一致してから配信中の同じキーを更新します。
3. `replaced` を確認します。再実行で新しい画像と退避済みの旧版が一致すると `already-replaced` と表示されます。端末が取得済みの画像は最長15分のアプリ内キャッシュで表示されることがあります。

`unpublished/replaced/<id>/<旧画像のSHA-256>.png` は運用担当が取得できます。旧版を再配信する場合は、その画像の許諾を確認して別の下書きバッチに登録し、配信中の新版のSHA-256を指定して差し替えます。

コマンドは同じ銘柄の差し替えをDBのロックで1件ずつ処理します。更新結果を確認できない場合、ロックが残ります。先行処理が終了したことを確認し、配信中の画像と退避画像を読み戻して新旧のSHA-256と照合します。配信結果を確認できたら、DBの管理者が `vinostoria_private.catalog_image_replacement_locks` で対象の `cuvee_id` と `operation_id` を照合し、`public.release_catalog_image_replacement_lock(cuvee_id, operation_id)` で解除します。その後、同じコマンドを再実行します。

## 先行適用された本番の履歴を揃える

2026-12-04 UTCの読み取りでは、本番34件のうち `20261203050000`、`20261203090000`、`20261203100000`、`20261203133000` が当時の `main` に合流する前に履歴登録されていました。この4件は適用済みとして保持します。`20261203110000`（LWIN試験導入）は `20261203133000` より古く、当日の本番履歴・テーブル・内部取込関数の照合で未適用と判断しました。対象に含める場合は次の手順で照合します。

1. 対象PRと依存PRが `main` に入り、そのコミットのCIが通過した時点で `supabase migration list --linked` を取り直します。ローカルに対応ファイルがない本番履歴があれば、コミットと照合します。LWINの版がすでに本番履歴にも現れた場合は通常の `supabase db push --linked --dry-run` に進みます。
2. `20261203110000` がローカル列だけにある場合、`vinostoria_private.wine_cuvee_lwin_links` の制約・RLS・権限と、内部の `vinostoria_private.install_catalog_with_sparkling(jsonb, jsonb)` および公開の `install_expanded_wine_catalog(jsonb, jsonb)` の定義・実行権限を、`main` の対象SQLと読み取りで比較します。未適用であれば `supabase db push --linked --include-all --dry-run` で `20261203110000` と反映予定の他の版（例 `20261204020200` のLWIN修正）だけが表示されることを確認し、本番反映時に `supabase db push --linked --include-all` を実行します。
3. 対象SQLの効果がすべて存在し、履歴だけの欠落と確認できた場合は `supabase migration repair 20261203110000 --linked --status applied` で記録します。SQLが一部だけ適用されている場合や定義が異なる場合は、差分を埋める移行をレビューしてから記録します。`repair` はSQL本体を実行しません。最後に `supabase migration list --linked` と `supabase db push --linked --dry-run` で照合し直します。

## 検証

別環境の銘柄ID、通常登録の非上書き、差し替え前の旧版退避、配信結果が分からないときの再実行防止を、外部サービスへの接続なしで確認できます。

```sh
deno test supabase/operations/publish_catalog_bottle_images_test.ts
```

### D-I Wine初回バッチの照合確認

2026-12-04、専用Supabaseに初回バッチの3銘柄と3枚を取り込みました。画像配信を再実行すると3枚とも登録済みになりました。認証済みゲストの読み戻しは全件でSHA-256が一致し、未認証の公開URLからは取得できませんでした。

画像を比較するSwiftコードをmacOSのApple Visionで実行し、専用SupabaseからOCR候補と画像を取得しました。比較先はマニフェストのD-I Wine画像です。入力には多田ワイナリーと酒販店が公開した以下のボトル写真を使いました。

| 入力 | 通常のOCRだけ | 通常のOCRと画像 | 生産者名だけをOCR入力にした場合の正解順位 |
| --- | --- | --- | --- |
| [シャルドネ 2024](https://harada-sake.jp/sorachi3/tada%20chard.png) | 候補なし | 候補なし | 2位 → 1位 |
| [ピノ・ノワール 2024](https://ninjin-koubou.com/img/20251019pn750.webp) | 候補なし | 候補なし | 1位 → 1位 |
| [ピノ・ノワール セレクション 2023](https://harada-sake.jp/sorachi3/tada%20pino.png) | 候補なし | 候補なし | 未収録。自動確定なし |
| [メルロ 2024](https://harada-sake.jp/sorachi3/tada%20merlo.png) | 候補なし | 候補なし | 未収録。自動確定なし |

生産者名だけの条件では、登録済み2枚の先頭候補の正解が1/2件から2/2件になり、上位3件は2/2件でした。通常のOCRでは登録済み2枚とも候補がなく、上位3件は両方式とも0/2件でした。未収録の写真の誤確定は、どちらの条件でも0/2件でした。候補順の調整は、OCRで得た最大3件の中で行います。

### レビュー後のラベル照合と公開前の確認

多田ワイナリーの日本語銘柄名は、生産者ページの商品名欄から収穫年を分けて登録します。英語名の `(Wild Yeast)` は「野生酵母」の訳です。D-I Wineの商品キーは画像の出典を照合するために記録します。 [シャルドネの生産者資料](https://ninjin-koubou.com/2024cd.html) · [ピノ・ノワールの生産者資料](https://ninjin-koubou.com/2024pn.html)

2026-12-04に、実ラベルを目で読んだ文字列を隔離Supabaseで照合しました。多田の2銘柄は `TADA` と `WINE` を別々の行として送っても、品種表記と合わせてどちらも正解が1位に出ました。ナカジマの `DOMAINE NAKAJIMA`、`CHARDONNAY`、`MIDO VINEYARD` と2024年も正解が1位でした。ペティアン、ピノ・ノワール セレクション、品種名だけの再現ケースでは、初回バッチの銘柄への誤確定は0/3件でした。 [多田シャルドネの表ラベル](https://ninjin-koubou.com/img/2024cd750a.webp) · [多田ピノ・ノワールの表ラベル](https://ninjin-koubou.com/img/20251019pn750b.webp) · [ナカジマのボトル写真](https://www.d-i.wine/wines/domaine-nakajima-chardonnay-2024)

同じApple Visionで画像から読み取った結果は次のとおりです。この表は画像で順位を調整する前の結果です。

| 入力 | OCRが拾った主な文字 | 正解の順位 |
| --- | --- | --- |
| [多田シャルドネのボトル](https://ninjin-koubou.com/img/2024cd750.webp) | `TADA`、`WINE`、野生酵母 | 2位 |
| [多田シャルドネの表ラベル](https://ninjin-koubou.com/img/2024cd750a.webp) | `WINE`、`CHARDONNAY`、2024。生産者名は欠落 | 候補に正解なし |
| [多田ピノ・ノワールのボトル](https://ninjin-koubou.com/img/20251019pn750.webp) | `Pinot Noir`、2024、野生酵母。生産者名は欠落 | 候補なし |
| [多田ピノ・ノワールの表ラベル](https://ninjin-koubou.com/img/20251019pn750b.webp) | `TADA`、`WINE`、`Pinot Noir`、2024 | 1位 |
| [ナカジマの配信用ボトル画像](https://www.d-i.wine/wines/domaine-nakajima-chardonnay-2024) | `Domaine Nakajima`、`Chardonnay`、2024。畑名は `Mido Vinyard` と誤読 | 1位 |

実物をiPhoneのカメラで撮影する検証を公開前に必ず実施します。登録3銘柄と似た未収録銘柄を使い、通常の撮影で正解が上位3件に入るか、別銘柄に自動確定しないかを確認します。ラベル別表記の再現テストと公開画像での結果は、実機確認とは別に記録します。
