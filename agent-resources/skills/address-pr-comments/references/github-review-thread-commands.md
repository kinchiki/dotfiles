# GitHub Review Thread Commands

未解決のレビュー指摘を取得する Step 1 と、対応済みのインラインレビュースレッドへ返信して解決する Step 10 では、これらのコマンドを使う。
レビュー要約の本文は実装の入力としてだけ扱い、インラインスレッドへの返信や解決の対象にはしない。
取得、返信、解決、書き戻しのコマンド規約については、このファイルを正典として扱う。

取得と書き込みで手段が変わっても、先頭コメントの数値 ID（`databaseId` / `database_id`）とスレッドの GraphQL ID を引き継ぐ。

## Fetch Review Threads

### コネクタ

コネクタでは `list_pull_request_review_threads` の `is_resolved` が false の thread について、`id`、`is_outdated` と全コメントを保持する。
`fetch` で `https://api.github.com/repos/OWNER/REPO/pulls/N/comments?per_page=100&page=1` を必要なページまで取得する。
各コメントの `database_id` を REST の `id` と照合し、`path`、`line`、`original_line`、`diff_hunk`、`body`、`user.login` を揃える。
返信先は `in_reply_to_id` のない先頭コメントの数値 ID、解決対象は thread の GraphQL ID とする。
照合できない場合は不足を報告し、対象を推測して書き込まない。
レビュー要約は `list_pull_request_reviews` から本文のあるものを取得する。

### gh

GraphQL の `reviewThreads` を主要な情報源として使う。
`isResolved == false` のスレッドだけを残し、GraphQL の `id` を後続の返信・解決ステップへ引き継ぐ。
`isOutdated` と `comments.nodes` の完全なペイロードは、トリアージの入力として保持する。

```bash
gh api graphql -f query='
query($owner:String!,$repo:String!,$pr:Int!){
  repository(owner:$owner,name:$repo){
    pullRequest(number:$pr){
      reviewThreads(first:100){ nodes{
        id isResolved isOutdated
        comments(first:50){ nodes{ databaseId path line originalLine diffHunk body author{login} } }
      }}
    }
  }
}' -F owner=OWNER -F repo=REPO -F pr=N --jq '.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved == false)'
```

レビュー要約の本文は別に取得する。

```bash
gh pr view N --repo OWNER/REPO --json reviews --jq '.reviews[] | select(.body != "") | {author:.author.login, state:.state, body:.body}'
```

## Reply To Review Threads

返信本文の先頭には、先頭コメントの `user.login`（REST）または `author.login`（GraphQL）を使って指摘者の `@` メンションを入れる。
実装済みの指摘には push の反映確認後に「対応済み」と返信する。
見送りの指摘には明示的に承認された場合だけ、メンションに続けて承認済みの見送り理由を記載する。

コネクタでは `reply_to_review_comment` の `comment_id` に先頭コメントの数値 ID、`comment` に承認範囲の返信本文を渡す。
`gh` では、返信本文を一時ファイルに書き、`-F body=@` に絶対パスを付けて渡す。
コマンドに本文を直接書くと、バッククォートなどで sandbox の除外が外れて失敗することがある。

```bash
gh api graphql -f query='
mutation($thread:ID!,$body:String!){
  addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:$thread,body:$body}){
    comment{url}
  }
}' -F thread=THREAD_ID -F body=@BODY_FILE
```

## Resolve Replied Threads

同じインラインスレッドへの返信が成功し、解決が承認されている場合だけ解決する。
コネクタでは `resolve_review_thread` の `thread_id` に GraphQL ID を渡し、対象の解決状態を確認する。
`gh` では次を使う。

```bash
gh api graphql -f query='
mutation($thread:ID!){
  resolveReviewThread(input:{threadId:$thread}){
    thread{id isResolved}
  }
}' -F thread=THREAD_ID
```
