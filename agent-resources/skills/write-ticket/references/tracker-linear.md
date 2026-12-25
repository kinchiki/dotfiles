# Linear

Linear のチケットを読み書きする直前に読む。
ツールは ToolSearch で `linear issue` を探して読み込む（MCP サーバーによって名前の接頭辞が異なる）。
Codex の Linear MCP が読み取り専用の場合は、`save_issue`・`save_comment` を `enabled_tools` に加え、ツールごとに `approval_mode = "prompt"` を設定するようユーザーに伝える。

## 操作

- チケットを読む: `get_issue` に `fields` を指定して返す項目を絞る。開始時と再開時は `title`、`description`、`url`、`status`、`assignee`、`team`、`parentId`、`gitBranchName`、`relations` を読む。子チケットは `list_issues` の `parentId` で一覧する。
- コメントを読む: 初回の入力取得では `list_comments` で人の議論を読む。再開時に読む場合は最新の数件にする。
- 本文を部分更新する: `save_issue` の `patch` を使い、description 全体を送らない。
- コメントする: `save_comment` に `issueId` と `body` を渡す。投稿したコメントは読み返さない。
- チケットを作る: `save_issue` に `team`、`title`、`description` を渡し、`id` を渡さない。子チケットは `parentId` を加える。
- 依存を張る: `save_issue` の `blockedBy` を使う。
- ステータスを着手済みにする: `save_issue` の `state` に `started` を渡す。
- 重複を探す: `list_issues` の `query` にキーワードを渡し、`fields` を `id`、`title`、`status`、`url` に絞る。

## patch

- `old_string` と `anchor` は、読み返したチケットの文字列をそのまま使う。保存時に箇条書きの `-` は `*` に、`[x]` は `[X]` に正規化される。
- 置換元が完全に一致しないと patch 全体が失敗する。失敗した場合だけチケットを読み直し、人の編集と重なる場合はユーザーに示す。
- 複数のチェックは1回の `save_issue` の `patch` にまとめる。応答は description 全体を返すため、書き込みの回数を増やさない。

## 折りたたみ

タスクの詳細と実装者向け詳細は、見出しごとに `>>> ## H2 の詳細` や `>>> ## 実装者向け詳細` で始め、単独の行の `>>>` で閉じる。
中の見出しは `###` にする。
コメントの長いコマンドや出力は、`>>> <内容が分かる見出し>` で始め、同じく `>>>` で閉じる。
