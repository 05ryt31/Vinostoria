# アカウント削除時のApple連携取り消し

`revokeAppleAuthorization` は削除処理のサーバーから呼ぶ。アプリからは、本人が削除を確定したときに取得した新しいApple認可コードを受け取る。照合するAppleのユーザーIDには、サーバーが現在のSupabaseアカウントの連携情報から取得した値を渡す。クライアントが指定したIDを照合先に使わない。

設定には、認可コードを発行したiOSアプリのバンドルID（Team IDなし）と、対応するSign in with Appleのクライアントシークレットを使う。シークレットはサーバーの機密設定で管理し、コード、応答、ログには含めない。認可コードと交換したトークンは取り消しの処理中だけ使用する。 [認可コードの交換](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens) · [トークンの取り消し](https://developer.apple.com/documentation/signinwithapplerestapi/revoke-tokens)

今後の削除フローでは、システム内の削除とApple連携取り消しの成否を個別に記録する。認可コードがなく自動取り消しができない場合にも、本人がアカウントを削除し、Apple側で手動解除できる導線が必要になる。 [Appleのアカウント削除手順](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple)

写真は、認証済みの本人IDに対応する `bottle-photos/〈ユーザーID〉/` 配下に絞り、Storage APIで削除する。写真の削除を確認してからSupabase Authのユーザーを完全削除する。削除中と削除後は既に発行されたセッションによる書き込みも拒否し、途中で失敗した場合は完了した工程を確認して再開する。 [Supabaseでのユーザー削除](https://supabase.com/docs/guides/auth/managing-user-data#deleting-users) · [Storageオブジェクトの削除](https://supabase.com/docs/guides/storage/management/delete-objects)
