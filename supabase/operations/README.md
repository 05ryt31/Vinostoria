# 匿名ゲストの利用状況を集計する

MVP期間中は匿名アカウントを保持する。最終サインインから90日以上経ったゲストの件数と、連携済みの本人確認情報、記録、写真、照合履歴の有無を集計する。サインイン日時がない場合は作成日時から数える。

読み取り権限を持つ運用用の接続先を `VINOSTORIA_AUDIT_DATABASE_URL` に設定し、リポジトリのルートから実行する。

```sh
psql "$VINOSTORIA_AUDIT_DATABASE_URL" -X -f supabase/operations/anonymous_guest_audit.sql
```

同じ基準日時で再集計するには `-v inactive_before=2026-09-01T00:00:00Z` を指定する。集計結果は件数を返す。

公開プロジェクトを準備するときは、SupabaseのAuthentication設定で匿名サインインの上限が同一IPあたり毎時30回であることを確認する。設定場所はSupabaseの認証制限を参照する。 [Supabaseの認証制限](https://supabase.com/docs/guides/auth/rate-limits)
