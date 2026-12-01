# アカウント削除時のApple連携取り消し

`revokeAppleAuthorization` は削除処理のサーバーから呼ぶ。アプリからは、本人が削除を確定したときに取得した新しいApple認可コードを受け取る。照合するAppleのユーザーIDには、サーバーが現在のSupabaseアカウントの連携情報から取得した値を渡す。クライアントが指定したIDを照合先に使わない。

削除処理を接続するときは、次の値をサーバーの環境変数から `AppleClientCredentials` に渡す。

| 環境変数 | フィールド | 値 |
| --- | --- | --- |
| `APPLE_SIGN_IN_CLIENT_ID` | `clientID` | 認可コードを発行したiOSアプリのバンドルID |
| `APPLE_SIGN_IN_TEAM_ID` | `teamID` | Apple DeveloperのTeam ID |
| `APPLE_SIGN_IN_KEY_ID` | `keyID` | Sign in with Appleの署名鍵のKey ID |
| `APPLE_SIGN_IN_PRIVATE_KEY` | `privateKeyPEM` | `.p8` ファイルのPEM全文。ヘッダー、フッター、改行を保持する |

サーバーは処理ごとに5分間有効なES256 JWTを生成し、認可コードの交換とトークンの取り消しに使う。Appleの公開鍵セットは同じEdge Functionインスタンス内で再利用する。署名鍵はサーバーの機密設定に保管する。生成したJWTと、認可コードと交換したトークンは取り消しの処理中だけ使用する。 [認可コードの交換](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens) · [トークンの取り消し](https://developer.apple.com/documentation/signinwithapplerestapi/revoke-tokens)

今後の削除フローでは、システム内の削除とApple連携取り消しの成否を個別に記録する。認可コードがなく自動取り消しができない場合にも、本人がアカウントを削除し、Apple側で手動解除できる導線が必要になる。 [Appleのアカウント削除手順](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple)

写真は、認証済みの本人IDに対応する `bottle-photos/〈ユーザーID〉/` 配下に絞り、Storage APIで削除する。写真の削除を確認してからSupabase Authのユーザーを完全削除する。削除中と削除後は既に発行されたセッションによる書き込みも拒否し、途中で失敗した場合は完了した工程を確認して再開する。 [Supabaseでのユーザー削除](https://supabase.com/docs/guides/auth/managing-user-data#deleting-users) · [Storageオブジェクトの削除](https://supabase.com/docs/guides/storage/management/delete-objects)
