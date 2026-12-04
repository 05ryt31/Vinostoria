# Debug ビルドでカタログの全銘柄を確認する

ローカルの検証データを入れた Debug ビルドでは、画面右上の「テスト用コレクション」を押すと、全銘柄の一覧と画像を確認できます。「通常画面へ」で元の画面に戻ります。アプリを開き直すと、通常どおりオンボーディングまたはホームから始まります。

## 検証データを生成する

616銘柄版をマージ前に確認する場合は、検証用の作業ツリーでカタログ側とアプリ側の変更を合わせます。 [カタログ PR #120](https://github.com/05ryt31/Vinostoria/pull/120) · [アプリ PR #124](https://github.com/05ryt31/Vinostoria/pull/124)

1. リポジトリのルートで `supabase start` を実行し、別ターミナルで `supabase functions serve install-mvp-catalog` を起動します。起動後に、ローカルの `install-mvp-catalog` を呼び出してカタログを取り込みます。実行方法とローカルの認証キーは [初期カタログを取り込む](../README.md#初期カタログを取り込む) を参照してください。呼び出し先は `http://127.0.0.1:55321` です。
2. `python3` と `psql` が使える環境で以下を実行します。`--db-port` はローカル PostgreSQL のポートを変更した場合に指定できます。

```sh
preview_root="$(mktemp -d)"
seed="$preview_root/VinostoriaCatalogPreview"
python3 supabase/operations/generate_catalog_preview.py "$seed"
```

スクリプトは `127.0.0.1:55322` のローカルマスターを読み取り専用で開き、銘柄ごとに1件を書き出します。`psql` に求められたらローカルDBのパスワードを入力します。検証コマンドから実行する場合は環境変数 `PGPASSWORD` を使えます。ユーザーの記録や撮影写真は抽出しません。年不明は一覧に加えず、登録済みのノンヴィンテージは明示します。出力先には新規ディレクトリを指定します。

切り抜き画像も確認する場合は、確認済みのPNGを同じローカルDBの銘柄IDで `<wine_cuvees.id>.png` と名付け、まとめたディレクトリを `--image-dir` に渡します。銘柄IDは環境ごとに採番されます。画像が見つかった銘柄だけに画像が表示され、画像なしでも全銘柄を確認できます。

確認済み画像をローカル Supabase の `catalog-images` に登録してある場合は、Supabase CLI の `--local` を指定し、`supabase --experimental storage cp --local "ss:///catalog-images/<銘柄ID>.png" "$verified_image_dir/<銘柄ID>.png"` で画像を保存できます。`$verified_image_dir` には検証用に作ったローカルディレクトリを指定します。

## Debug アプリに投入する

検証用の iOS Simulator に Xcode の Debug ビルドをインストールし、アプリを終了してから実行します。

```sh
xcrun simctl list devices booted
# <SimulatorのUDID> は検証用の端末に置き換える
simulator_udid='<SimulatorのUDID>'
container="$(xcrun simctl get_app_container "$simulator_udid" app.vinostoria.ios data)" &&
  mkdir -p "$container/Documents" &&
  ditto "$seed" "$container/Documents/VinostoriaCatalogPreview"
```

Simulator で更新する場合は、検証アプリを終了し、アプリコンテナ内の `Documents/VinostoriaCatalogPreview` だけを取り除いてからコピーします。

実機で確認する場合は、Xcodeから入れた検証用 Debug ビルドのアプリを終了します。`xcrun devicectl list devices` で検証用端末のIDを確かめ、以下を実行します。

```sh
device_id='<検証用端末のID>'
xcrun devicectl device copy to --device "$device_id" \
  --domain-type appDataContainer --domain-identifier app.vinostoria.ios \
  --source "$seed" --destination Documents/VinostoriaCatalogPreview
xcrun devicectl device info files --device "$device_id" \
  --domain-type appDataContainer --domain-identifier app.vinostoria.ios \
  --subdirectory Documents/VinostoriaCatalogPreview
```

アプリを起動し、「テスト用コレクション」を押すと、一覧上部の銘柄数と画像数が生成時の件数に一致することを確認できます。検証後は、アプリ内の検証ディレクトリと、この手順で作成した一時ディレクトリを片付けます。
