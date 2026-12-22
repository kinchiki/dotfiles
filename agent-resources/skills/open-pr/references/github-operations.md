# GitHub 操作

## 手段の選択

1. 環境の制限と優先指示に従う。
   優先するコネクタで操作できるなら、`gh` の試行や権限の引き上げは不要とする。
2. 指定がなければ必要な読み取りを `gh` 単独で実行する。
   sandbox の有無、複合コマンドやスクリプトの失敗だけで利用不可と判断しない。
3. 単独実行の結果を操作ごとに判断する。
   対象の不存在や権限不足なら、まず対象と権限を確認する。
   CLI 未導入、設定の読み取り拒否、認証失敗などで操作できなければ、利用可能な GitHub コネクタ / MCP を探す。
   どの手段でもできない操作だけ、不足情報とともにユーザーに依頼する。

読み取りの成功は書き込み権限を保証しない。
書き込みは各スキルの承認範囲を守り、拒否された操作を別経路で強行しない。
結果が不明なら対象を再取得し、未反映と確認できるまで再実行しない。
`git fetch` と `git push` の可否はそれぞれ `gh` とは独立に判断し、実行できない場合は通常ターミナルでの操作を依頼する。

## PR の特定

PR 番号、`owner/repo#123`、PR URL の順に指定を優先する。
未指定なら現在のブランチに対応する PR を探し、head のリポジトリとブランチを照合する。
一意に決まらなければ PR 番号を確認する。

- `gh` では `gh pr view [番号またはURL] --json number,url,title,body,state,baseRefName,headRepositoryOwner,headRepository,headRefName,headRefOid` を使う。
  別リポジトリの番号には `--repo OWNER/REPO` を付ける。
- コネクタでは未指定時だけ `search_prs` の `head:<branch>` で候補を絞り、`get_pr_info` で詳細を取得する。

以降は確定したリポジトリと PR 番号または URL を使う。

## push と反映確認

承認対象の commit が確定したら、push 先のリポジトリ、ブランチ、`git rev-parse HEAD` の SHA を記録する。
既存 PR では head 側を対象とし、push 先が一致することを確認する。
承認後、反映済みなら push を省略し、未反映なら指定の push コマンドを単独で実行する。

- PR 作成前は `git ls-remote --heads origin refs/heads/<branch>` で確認する（取得先と push 先が異なる場合は push 先を指定する）。
  コネクタでは `fetch` で push 先の `https://api.github.com/repos/OWNER/REPO/branches?per_page=100&page=1` を必要なページまで取得し、対象ブランチの `commit.sha` を確認する。
- 既存 PR では同じ PR を再取得し、head のリポジトリ、ブランチ、SHA（`headRefOid` または `head_sha`）を確認する。

手動 push でも同じ照合を行う。
記録した対象、現在のローカルブランチと HEAD、リモートの反映結果が一致しない場合や確認できない場合は、PR 作成・返信・解決に進まない。
