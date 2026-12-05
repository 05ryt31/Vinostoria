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

[初回バッチのマニフェスト](../../docs/catalog-di-wine-images.json)に記載した3枚を配信します。先に `install-mvp-catalog` で銘柄を取り込みます。マニフェストの各 `sourceUrl` にある透過PNGを取得し、再保存する前のファイルが `sha256` と一致することを確認します。各PNGを非公開の下書きバケットの `objectPath` に登録し、上の事前確認と登録を実行します。

画像は提供された切り抜きのまま配信します。アプリのマイページに D-I Wine (d-i.wine) と CC BY 4.0 を表示します。銘柄情報は生産者の資料で確認します。 [D-I WineのAPIと利用条件](https://www.d-i.wine/developers)

## 掲載条件を記録する

小売店・輸入元・メーカーのサイトに掲載されている画像も、配信前にアプリでの掲載と背景の切り抜きの両方を確認します。管理担当は画像ごとの `files` 項目に `sha256` と `usagePermission` を記録します。`evidence` には画像に適用される利用規約URL、または運用担当が参照できる許諾記録の管理番号を記載します。`terms` には掲載先・期間・地域・クレジットなど該当する条件を記載し、非公開の契約書や担当者の個人情報はGitに入れません。

| `usagePermission` の項目 | 記録内容 |
| --- | --- |
| `rightsHolder`、`evidence`、`terms` | 権利者、確認根拠、条件 |
| `checkedOn` | 確認日（`YYYY-MM-DD`） |
| `appDisplayAllowed`、`cutoutAllowed` | アプリ掲載と切り抜きの許可をそれぞれ `true` で記録 |

既存マニフェストの出典情報は素材の取得元です。許諾根拠を確認できた画像だけのマニフェストで `--apply` します。確認記録が欠けた画像が含まれると配信前に停止します。

## 配信済み画像を差し替える

新バッチの対象画像と掲載条件を確定し、検証環境で照合先とSHA-256を確認します。運用担当は配信中の該当UUIDのPNGを退避し、その1件を Storage API または Dashboard で削除してから対象だけのマニフェストで事前確認と `--apply` を再実行します。失敗時は退避した画像を同じキーに戻します。

## 先行適用された本番の履歴を揃える

2026-12-04 UTCの読み取りでは、本番34件のうち `20261203050000`、`20261203090000`、`20261203100000`、`20261203133000` が当時の `main` に合流する前に履歴登録されていました。この4件は適用済みとして保持します。`20261203110000`（LWIN試験導入）は `20261203133000` より古く、当日の本番履歴・テーブル・内部取込関数の照合で未適用と判断しました。対象に含める場合は次の手順で照合します。

1. 対象PRと依存PRが `main` に入り、そのコミットのCIが通過した時点で `supabase migration list --linked` を取り直します。ローカルに対応ファイルがない本番履歴があれば、コミットと照合します。LWINの版がすでに本番履歴にも現れた場合は通常の `supabase db push --linked --dry-run` に進みます。
2. `20261203110000` がローカル列だけにある場合、`vinostoria_private.wine_cuvee_lwin_links` の制約・RLS・権限と、内部の `vinostoria_private.install_catalog_with_sparkling(jsonb, jsonb)` および公開の `install_expanded_wine_catalog(jsonb, jsonb)` の定義・実行権限を、`main` の対象SQLと読み取りで比較します。未適用であれば `supabase db push --linked --include-all --dry-run` で `20261203110000` と反映予定の他の版（例 `20261204020200` のLWIN修正）だけが表示されることを確認し、本番反映時に `supabase db push --linked --include-all` を実行します。
3. 対象SQLの効果がすべて存在し、履歴だけの欠落と確認できた場合は `supabase migration repair 20261203110000 --linked --status applied` で記録します。SQLが一部だけ適用されている場合や定義が異なる場合は、差分を埋める移行をレビューしてから記録します。`repair` はSQL本体を実行しません。最後に `supabase migration list --linked` と `supabase db push --linked --dry-run` で照合し直します。

## 検証

別環境の銘柄ID、画像のハッシュが違う場合の中断、既存ファイルの非上書き、再実行を、外部サービスへの接続なしで確認できます。

```sh
deno test supabase/operations/publish_catalog_bottle_images_test.ts
```

### D-I Wine初回バッチの照合確認

2026-12-04、専用Supabaseに初回バッチの3銘柄と3枚を取り込みました。画像配信を再実行すると3枚とも登録済みになりました。認証済みゲストの読み戻しは全件でSHA-256が一致し、未認証の公開URLからは取得できませんでした。

画像を比較するSwiftコードをmacOSのApple Visionで実行し、専用SupabaseからOCR候補と画像を取得しました。比較先はマニフェストのD-I Wine画像です。入力には多田ワイナリーと酒販店が公開した以下のボトル写真を使いました。スマートフォンで撮影した写真を使う場合の精度は、公開前に別途確認します。

| 入力 | 通常のOCRだけ | 通常のOCRと画像 | 生産者名だけをOCR入力にした場合の正解順位 |
| --- | --- | --- | --- |
| [シャルドネ 2024](https://harada-sake.jp/sorachi3/tada%20chard.png) | 候補なし | 候補なし | 2位 → 1位 |
| [ピノ・ノワール 2024](https://ninjin-koubou.com/img/20251019pn750.webp) | 候補なし | 候補なし | 1位 → 1位 |
| [ピノ・ノワール セレクション 2023](https://harada-sake.jp/sorachi3/tada%20pino.png) | 候補なし | 候補なし | 未収録。自動確定なし |
| [メルロ 2024](https://harada-sake.jp/sorachi3/tada%20merlo.png) | 候補なし | 候補なし | 未収録。自動確定なし |

生産者名だけの条件では、登録済み2枚の先頭候補の正解が1/2件から2/2件になり、上位3件は2/2件でした。通常のOCRでは登録済み2枚とも候補がなく、上位3件は両方式とも0/2件でした。未収録の写真の誤確定は、どちらの条件でも0/2件でした。候補順の調整は、OCRで得た最大3件の中で行います。
