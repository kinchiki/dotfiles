# PR 本文の取得と更新

`../../open-pr/references/github-operations.md` の「手段の選択」「PR の特定」に従い、title と body を取得する。
更新後も同じ PR を同じ手順で再取得して本文を照合する。

承認された本文だけを更新する。

- `gh` では新しい本文を一時ファイルに書き、`gh pr edit <PR URL> --body-file BODY_FILE` を実行する。
- コネクタでは `update_pull_request` に対象リポジトリ、PR 番号と `body` だけを渡す。
