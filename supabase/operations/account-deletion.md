# アカウント削除

マイページの「アカウントを削除」から、Edge Function `delete-account` を本人のセッションで呼ぶ（concept.md §5.1、Issue #55）。処理は次の順に進み、どの工程も再実行できる。

1. 現在のSupabaseアカウントを取得する。Appleで登録した会員は、アプリが削除の確定時に取得した認可コードで連携を取り消す。別のApple Accountで認証した場合と、取り消しに失敗した場合は、データを消さずに `409` を返す。
2. 本人が「Apple連携を取り消さずに削除する」を選んだ場合だけ、取り消しを省略して進める。アプリは削除後にAppleの[手動解除の手順](https://support.apple.com/ja-jp/102571)を案内する。
3. `vinostoria_private.account_deletions` に開始を記録する。記録がある間と削除後は、以前に発行されたセッションでもボトル写真を読み書きできない。
4. `bottle-photos/〈ユーザーID〉/` の写真を削除し、Supabase Authのユーザーを削除する。記録、スキャン履歴、図鑑・バッジ、読了は `auth.users` からの連鎖削除で消える。
5. 完了日時を記録する。`apple_revocation` には `not_linked`／`revoked`／`skipped` のいずれかが残る。

デプロイ時は `supabase functions deploy delete-account` を実行し、下表のシークレットを設定する。シークレットが未設定または無効な場合、Appleで登録した会員には取り消しを省略して削除するかを確認し、結果は `skipped` として残る。

## Apple連携の取り消し

`revokeAppleAuthorization` は削除処理のサーバーから呼ぶ。アプリからは、本人が削除を確定したときに取得した新しいApple認可コードを受け取る。照合するAppleのユーザーIDには、サーバーが現在のSupabaseアカウントの連携情報から取得した値を渡す。クライアントが指定したIDを照合先に使わない。

削除処理を接続するときは、次の値をサーバーの環境変数から `AppleClientCredentials` に渡す。

| 環境変数 | フィールド | 値 |
| --- | --- | --- |
| `APPLE_SIGN_IN_CLIENT_ID` | `clientID` | 認可コードを発行したiOSアプリのバンドルID |
| `APPLE_SIGN_IN_TEAM_ID` | `teamID` | Apple DeveloperのTeam ID |
| `APPLE_SIGN_IN_KEY_ID` | `keyID` | Sign in with Appleの署名鍵のKey ID |
| `APPLE_SIGN_IN_PRIVATE_KEY` | `privateKeyPEM` | `.p8` ファイルのPEM全文。ヘッダー、フッター、改行を保持する |

サーバーは処理ごとに5分間有効なES256 JWTを生成し、認可コードの交換とトークンの取り消しに使う。Appleの公開鍵セットは同じEdge Functionインスタンス内で再利用する。署名鍵はサーバーの機密設定に保管する。生成したJWTと、認可コードと交換したトークンは取り消しの処理中だけ使用する。 [認可コードの交換](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens) · [トークンの取り消し](https://developer.apple.com/documentation/signinwithapplerestapi/revoke-tokens)

[Appleのアカウント削除手順](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple) · [Supabaseでのユーザー削除](https://supabase.com/docs/guides/auth/managing-user-data#deleting-users) · [Storageオブジェクトの削除](https://supabase.com/docs/guides/storage/management/delete-objects)
