# Vinostoria（ヴィノストーリア）

> その一杯には、まだ知らない物語がある。
> Every wine has a story worth discovering.

飲んだワインを記録しながら、その1本の背景（ぶどう・土地・造り手）を知り、飲むたびに少しずつワインがわかっていく iOS アプリ。

中心にあるのは「みんなの評価・価格」ではなく「自分が飲んだ1本」。

大切なのは知識を覚えることではなく、知ること自体を楽しむこと。専門知識よりも好奇心を中心にしています。

![Vinostoria](brand/wordmark-vinostoria.png)

## コア体験

```
ボトルをスキャン
  → ストーリーカードをめくる（ぶどう → 土地 → 造り手 → グラス、発見は1〜3件）
  → 飲む（注目ポイントを意識して）
  → かんたん記録（必須は5段階の星評価だけ。味の項目は任意・バー形式）
  → 過去の1本とのつながり ／ ワイン世界地図が色づく
  → 次の1本の提案
```

- 入口はスキャンのみ。スキャンしたボトルの写真そのものがコレクションになる
- ホームはダッシュボード型（最新の1本、スキャンCTA、ショートカット、コレクション）
- タブはアイコンのみ5要素：ホーム／世界地図／中央スキャン／図鑑／マイページ

## リリース計画

| フェーズ | 内容 |
|---|---|
| MVP | ボトルスキャン＆写真記録、ストーリーカード（発見1〜3件）、かんたん記録、過去の1本とのつながり、ワイン世界地図（国・主要産地レベル） |
| v1.1 | 地図の産地掘り下げ、ぶどう品種図鑑、ワイン用語ガイド、実績バッジ |
| v1.2 | 次の1本の提案、サブスクリプション |
| v2 | EC（まずは提携ショップへの送客から） |

## 技術構成

| 項目 | 採用 |
|---|---|
| クライアント | SwiftUI（iOS 26 以降、Liquid Glass） |
| バックエンド | Supabase（PostgreSQL / Auth / Storage / Edge Functions） |
| 認証 | 匿名ゲスト、Sign in with Apple |
| OCR | Apple Vision（端末上） |
| 課金 | StoreKit 2 |

## iOS の開発

Xcode 26 以降で `Vinostoria.xcodeproj` を開き、`Vinostoria` スキームを iOS 26 以降の iPhone シミュレータで実行します。
共通部品のプレビューは [DesignSystemPreviews.swift](Vinostoria/Previews/DesignSystemPreviews.swift)、タブバーのプレビューは [AppShell.swift](Vinostoria/App/AppShell.swift) にあります。
UIの固定文言は日本語で、日付の書式は端末の地域設定に従います。

### 認証を設定する

`Config/Example.xcconfig` を `Config/Local.xcconfig` にコピーし、プロジェクトのURLとSupabaseのPublishable keyを設定します。`Local.xcconfig` はGitの追跡対象外です。ローカルSupabaseをDebugのシミュレーターから使う場合は、`http:$(VINOSTORIA_URL_SLASH)/127.0.0.1:55321` と設定します。同じビルドでは `VINOSTORIA_SUPABASE_URL` と `VINOSTORIA_SUPABASE_PUBLISHABLE_KEY` の環境変数や、従来の `anon` キーも使えます。

Sign in with Appleを実機で確認するには、Apple Developerで `app.vinostoria.ios` のApp IDに対応する機能を有効にします。Xcodeで対象のTeamを選択して署名します。Supabase Authでは匿名サインイン、手動ID連携、Appleプロバイダーを有効にし、AppleのClient IDsに同じApp IDを設定します。

マイページからAppleでサインインし、端末を替えた後もコレクションを開けます。サインイン済みの場合はマイページからこの端末のセッションを終了できます。保存画面では `RecordSaveButton` に下書きのIDと元の所有者を持つ `RecordSaveDraft` を渡します。保存処理は `RecordSaveAuthorization` の下書きと保存先を照合して、その1件を保存します。すでに登録したAppleアカウントへ切り替えた場合も、保存先には確認したユーザーIDを使います。

初回スキャンの前に20歳以上かを確認します。ゲストには、最初の記録を保存する時点でSign in with Appleを案内します。

## Supabase のローカル開発

Dockerを起動し、リポジトリのルートで実行します。

```sh
supabase start
supabase test db --local
```

APIは `127.0.0.1:55321`、Studioは `127.0.0.1:55323` で開けます。空の開発DBから検証し直すときは `supabase db reset --local` を実行します。ローカルデータを作り直し、`supabase/migrations/` と `supabase/seed.sql` を適用します。

マスターの書き込みは Edge Functions が `service_role` で行います。ワイン用語ガイドはセッションを作成せずに読めます。ワインのカタログを読むには Supabase Auth のセッションが必要です。初回スキャンで取得する匿名ゲストセッションでも読めます。日本語名が未登録のマスターは元の名前を表示します。

記録と写真は所有者だけが操作できます。記録の `tasted_on` にはクライアントから飲んだ日の現地日付を送ります。任意のメモは改行なしで140文字までです（PostgreSQL の `char_length` で計数）。写真は非公開バケット `bottle-photos` の `<ユーザーID>/<ファイル名>` に保存します。1枚の上限は20 MiBで、JPEG、HEIC、HEIF、PNG、WebPに対応します。

`identify-wine-label` は照合に成功した時点で、候補が0件の場合も `scan_attempts` に1件記録します。ユーザーIDはサーバーで認証し、`attempt_id` には写真のIDを使います。同じユーザーが同じ写真で再試行しても1件として数えます。MVPではスキャンと記録を回数を問わず利用できます。

### 初期カタログを取り込む

[初期カタログ](supabase/functions/install-mvp-catalog/catalog.json) の12銘柄には、対象年とストーリーカードの出典があります。[照合カタログの追加分](supabase/functions/install-mvp-catalog/catalog-expansion.json) には、国内の取扱銘柄と海外の主要産地から選んだ604銘柄の出典とラベル表記があります。照合カタログは計616銘柄で、必要な年は銘柄選択後に確認できます。

マイグレーションの適用後、運用担当が `install-mvp-catalog` を呼び出すと、初期カタログと照合カタログの追加分が入ります。接続先を `VINOSTORIA_API_URL` に、そのプロジェクトの既定シークレットキーを `VINOSTORIA_SERVICE_KEY` に設定します。応答は今回公開したストーリーの件数です。銘柄の件数は `wine_cuvees` で確認できます。同じ版を再度取り込むと新規に公開したストーリーは `0` 件です。610銘柄版では、初期の5つの下位産地にナパ・ヴァレー、ソノマ、ウィラメット・ヴァレーを加え、計8か所を収録します。シャンパーニュは主要産地として収録し、取り込み後に公開する実績は50種です。

```sh
printf 'header = "apikey: %s"\n' "$VINOSTORIA_SERVICE_KEY" |
  curl --fail-with-body --request POST --config - "$VINOSTORIA_API_URL/functions/v1/install-mvp-catalog"
```

従来の `service_role` キーを使うローカル環境では、`Authorization: Bearer` ヘッダーで渡します。

### カタログ画像を配信する

カタログ画像は非公開のSupabase Storage `catalog-images` に保存します。生産者・銘柄の識別名を対象環境の `wine_cuvees.id` に変換し、確認済みの透過PNGを `<id>.png` として配信します。 [カタログ画像の配信手順](supabase/operations/catalog-bottle-images.md)

認証済みのアプリは同じ銘柄の画像をコレクション・地図・実績・つながりの記録カードに使います。画像を表示できない場合は撮影写真を使い、記録詳細では本人の撮影写真を表示します。カタログ画像はアプリのメモリに15分保持します。Storageが画像未登録（エラーコード404）を返した場合は、その結果を5分保持します。

### 本番に反映する

対象の変更と依存PRを `main` にマージし、そのコミットの必要なCIが通過したことを確認します。運用担当は同じコミットをチェックアウトし、本番プロジェクトへの接続先を確認してから `supabase migration list --linked` でリポジトリと本番の履歴を照合します。 [先行適用がある場合の照合・復旧手順](supabase/operations/catalog-bottle-images.md#先行適用された本番の履歴を揃える)

履歴を確認できたら、必要な変更をマイグレーション、Edge Functions、カタログ取り込み、画像配信の順で反映します。画像配信前にバケット設定を揃え、事前確認で対象件数と保存先を確認してから登録します。

### ワイン用語ガイドの初期用語を登録する

マイグレーション適用後、運用担当が `install-wine-terms` をデプロイし、`install-mvp-catalog` と同じサービスキーで呼び出します。初期用語8語を出典付きで登録します。応答は登録または出典を補完した用語の件数です。すでに存在する用語の本文は保持します。

```sh
printf 'header = "apikey: %s"\n' "$VINOSTORIA_SERVICE_KEY" |
  curl --fail-with-body --request POST --config - "$VINOSTORIA_API_URL/functions/v1/install-wine-terms"
```

### ストーリーとヴィンテージを訂正する

公開後に誤りが見つかった版は、サーバー側の管理処理で取り下げます。訂正版が用意できたら、同じ銘柄と対象年の新しい版を公開して関連づけます。公開担当者のIDが確認できる場合は、公開時に `published_by` へ記録できます。

公開したストーリーが参照する収穫年を訂正するときは、正しい年のヴィンテージ行と出典を登録し、その行にストーリーの新しい版を公開します。旧版を取り下げ、既存の記録と出典の参照は保ちます。

## ドキュメント

- [AGENTS.md](AGENTS.md) — 開発ガイド（決定事項・絶対ルール・未決定事項）
- [docs/concept.md](docs/concept.md) — コンセプト・機能まとめ（正本）
- [docs/mvp-acceptance.md](docs/mvp-acceptance.md)・[docs/phase-2-acceptance.md](docs/phase-2-acceptance.md) — 受け入れ条件と検証方法
- [docs/figma-wireframe-prompt.md](docs/figma-wireframe-prompt.md) — Figma ワイヤーフレーム作成プロンプト
- [docs/ui-image-prompts.md](docs/ui-image-prompts.md) — UI イメージ画像生成プロンプト集
- ブランド画像は [brand/](brand/)（アイコン／ワードマーク／キービジュアル）

ブランドカラー：バーガンディ `#2E100B`／アイボリー `#F3EBD9`／アンティークゴールド `#C6A15B`

## ステータス

MVPとv1.1の実装範囲と確認方法は、上の受け入れ文書を参照してください。v1.2以降の未決事項はconcept.md §9に記載しています。
