# Phase 2受け入れ確認

v1.1の受け入れ条件を、機能ごとの検証方法と対応づける。

| Issue | 確認する操作 | テストと確認方法 |
| --- | --- | --- |
| #15 | 国を開いて主要産地と下位産地を見る。産地を選んで記録詳細を開く。下位産地が不明な記録は主要産地から開く | `testScannedStoryLeadsToTastingSaveRetryAndMap` はiOS CI。 `wine_map_progress.test.sql` は複数階層、下位産地がない記録、所有者の分離を検証。 `mvp_catalog.test.sql` は対象年への出典付き産地の追加を検証。 |
| #16 | 2品種の図鑑で、記録後に発見済みの品種と発見数を見る | `testScannedStoryLeadsToTastingSaveRetryAndMap` はiOS CI。 `record_achievements.test.sql` は保存時の発見と重複防止を検証。 |
| #17 | サインイン前に用語と説明を読み、出典リンクを確認する | `testWineTermsAreReadableBeforeSigningInOrScanning` はiOS CI。 `wine_terms.test.sql` は8語と出典の公開、登録権限、再実行を検証。 |
| #18 | 読了・保存後の実績を見る。同じ銘柄の別年・別版を読んでも1件。保存時に別アカウントへ切り替えた場合は、完了済みの1件を保存先に記録する | `testCompletedStoryFollowsSavedRecordAndKeepsTheNewOwnersResult` と保存結果のUIテストはiOS CI。 `story_achievements.test.sql` は銘柄単位の集計、再送、旧データ、所有者の分離を検証。 |
| #28 | 収穫年が分かる手入力を含めて記録の実績を取得する。3か国目・5か国目で実績を2つ同時に取得する | `record_achievements.test.sql` は同じワインの二重計上防止、同時付与、再試行、直接書き込みの拒否を検証。 |

ローカルDBの検証は `supabase test db --local` と `supabase db lint --local --schema public,vinostoria_private --fail-on error` で実行する。
