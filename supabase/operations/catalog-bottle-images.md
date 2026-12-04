# 検証済みのカタログ画像を配信する

対象はカタログのボトル画像です。画像マニフェスト（`docs/catalog-expansion-*-images.json`）には、目視で検証した透過PNGの置き場所と検証値を記録します。撮影写真は利用者ごとに別のバケットで管理します。

下書きバケットの画像は `catalog-image-drafts/<バッチ>/<生産者slug>/<銘柄slug>.png` にあります。slug は銘柄や生産者を表す固定の文字列です。配信コマンドはその2つのslugから**配信先の** `wine_cuvees.id` を照合し、非公開の `catalog-images/<id>.png` にコピーします。データベースが発行するIDは環境ごとに異なります。

## 事前確認と登録

1. 対象の銘柄を配信先のカタログに取り込み、配信用バケットのマイグレーションが適用済みであることを確認します。掲載と加工の利用条件を確認したバッチのマニフェストを選びます。本番への配信は [本番反映の手順](../../README.md#本番に反映する) に従います。
2. シェルに `VINOSTORIA_DRAFT_API_URL`、`VINOSTORIA_DRAFT_SERVICE_KEY`、`VINOSTORIA_TARGET_API_URL`、`VINOSTORIA_TARGET_SERVICE_KEY` を設定します。API URLはプロジェクトのURL、キーは運用用のsecret keyまたは従来の `service_role` キーです。入手元と配信先が同じプロジェクトであれば、それぞれに同じ接続情報を設定できます。キーをコマンドの引数、Git、作業ログに記録しないでください。
3. Deno 2を使い、リポジトリのルートからプレビューを実行します。例のホスト名とマニフェスト名を実際の値に置き換えます。

   ```sh
   manifest=docs/catalog-expansion-500-images.json
   deno run --allow-read="$manifest" \
     --allow-env=VINOSTORIA_DRAFT_API_URL,VINOSTORIA_DRAFT_SERVICE_KEY,VINOSTORIA_TARGET_API_URL,VINOSTORIA_TARGET_SERVICE_KEY \
     --allow-net=draft-project.supabase.co,target-project.supabase.co \
     supabase/operations/publish_catalog_bottle_images.ts "$manifest"
   ```

4. 結果の `targetObjectPath` と、登録予定の `upload`、同一画像を確認済みの `unchanged` を確認します。すべて問題なければ、同じコマンドの末尾に `--apply` を追加して登録します。登録結果は `uploaded` です。

コマンドは書き込み前に全件の銘柄ID、PNGの画像情報、マニフェストに記録した容量・画素数・SHA-256（ファイルの照合値）を確認します。銘柄が一意に決まらない場合や、配信先に異なる画像がある場合はエラーで中断します。既存の画像は上書きしません。途中で通信が切れた場合は同じコマンドを再実行できます。登録後に読み戻しが成功した画像と、既存の画像と同じSHA-256を確認できたものは再登録を省きます。

## 検証

別環境の銘柄ID、画像のハッシュが違う場合の中断、既存ファイルの非上書き、再実行を、外部サービスへの接続なしで確認できます。

```sh
deno test supabase/operations/publish_catalog_bottle_images_test.ts
```
