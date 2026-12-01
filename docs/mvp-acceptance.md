# MVP受け入れ確認

Phase 1の受け入れ条件を、機能ごとの確認方法と対応づける。iOS CIで実行するUIテストは6件。写真ライブラリ、実カタログ、ローカルSupabaseを使うUIテスト4件は、必要な設定と写真を用意した端末で実行する。

| Issue | 確認する操作 | テストと確認方法 |
| --- | --- | --- |
| #3・#4 | ゲストが写真を取り込み、初回保存時にAppleを案内。写真を本人だけが読める | `testManualDraftsStaySeparateAndCanContinueToTastingWithoutAStory` はiOS CI。 `testScanImportsPhotoFromSystemLibrary` と `testPrivatePhotoCanBeSavedAndReadThroughItsWineRecord` は写真を用意したシミュレータとローカルSupabase。 |
| #5・#6・#25 | Visionでラベルを読む。候補を選び、収穫年だけ確認する。候補に戻っても下書きと写真が残る | `WineIdentificationTests` と上記候補UIテストはiOS CI。 `testImportedLabelOpensMatchingStoryCover` と `wine_label_match.test.sql` はローカルSupabase。 |
| #7・#26 | 4テーマを順番に読む。発見と出典を確認し、グラスの注目ポイントを持って試飲へ進む | `testScannedStoryLeadsToTastingSaveRetryAndMap` はiOS CI。 `wine_stories.test.sql` と `mvp_catalog.test.sql` は公開と訂正版を検証。 |
| #8 | 星だけで保存できる。応答が途切れた場合も同じ1本に最新の評価とメモが入る | `testRetryReconcilesTheFirstRecordSavedAfterAnExplicitAccountSwitch` はiOS CI。 `save_wine_record.test.sql` は所有者とリクエストの前後関係を検証。 |
| #9・#10・#11 | 初回と2本目の発見、同じ銘柄の別年、国から産地・記録詳細へ進む導線、年不明の産地表示 | `testScannedStoryLeadsToTastingSaveRetryAndMap` はiOS CI。 `wine_record_discovery.test.sql`、`wine_map_progress.test.sql`、`wine_record_details.test.sql`、`wine_cuvee_metadata.test.sql` はローカルSupabase。 |
| #12・#13 | 最新の1本、コレクション検索、マイページから戻ったときの表示、ログアウトによる記録と地図の消去 | `testReturningTasterCanOpenAndFindTheNewRecordFromHome`、`testScannedStoryLeadsToTastingSaveRetryAndMap` はiOS CI。 `wine_collection.test.sql` はローカルSupabase。 |
| #14・#33 | 初回スキャン前の年齢確認、ゲストセッションの再利用 | `testFirstScanConfirmsAgeBeforeGuestAndPersistsOnThisDevice` はiOS CI。 `testLocalSupabaseGuestSurvivesRelaunch` はローカルSupabase。 |

DBの検証は `supabase test db --local` と `supabase db lint --local --schema public,vinostoria_private --fail-on error` で実行する。Phase 1レビュー修正では14ファイル255件が通過した。

## 2026-11-30の決定

- 初回スキャン前に20歳以上か自己申告し、確認状況を端末に保存する。スキャンと記録に回数制限を設けず、ゲストの初回保存時にAppleを案内する。 [Issue #14](https://github.com/05ryt31/Vinostoria/issues/14)
- 初期カタログは、ブルゴーニュとカリフォルニアのピノ・ノワールとシャルドネを各3銘柄収録する。12銘柄すべてに公式資料で確認した共通の産地・品種・スタイルを収録する。ストーリーは収穫年別12版と銘柄共通5版を収録する。 [初期カタログ](../supabase/functions/install-mvp-catalog/catalog.json)
- MVP期間中は匿名アカウントを保持し、最終サインインから90日以上経ったゲストを集計する。公開環境の匿名サインインは、同一IPあたり毎時30回で開始する。 [Issue #33](https://github.com/05ryt31/Vinostoria/issues/33)
- マイページから本人がアカウント削除を開始できる仕様を確定した。ゲストにも提供し、登録済み利用者のApple連携も取り消す。削除機能の確認、Apple認証成功の実機確認、アプリのデータ収集内容とApp Store Connectの申告の照合を公開前に行う。 [Issue #14](https://github.com/05ryt31/Vinostoria/issues/14) · [削除実装 #55](https://github.com/05ryt31/Vinostoria/issues/55) · [Appleのアカウント削除要件](https://developer.apple.com/go/?id=ar-ad-support)
