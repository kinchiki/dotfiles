# Follow-up Workflow Details

## Resolve PR Metadata

`../../open-pr/references/github-operations.md` の「手段の選択」「PR の特定」に従い、作成した PR の URL を使う。
`open-pr` で確認済みの情報は再利用する。

## Wait And Poll

`gh` を使う場合は次を単独で実行する。
Claude Code の除外設定を使う場合は表記どおりのパスで、それ以外はこのスキルの配置先から実行する。

```bash
~/.claude/skills/open-pr-followup/scripts/poll-pr-signals.sh --pr <PR-URL> --initial-wait-seconds 300 --poll-interval-seconds 180 --max-polls 3
```

初回はユーザー指定または300秒後に確認し、CI が pending または AI review が未検出なら180秒ごとに最大3回追加確認する。
実行時間の上限を超える場合はバックグラウンドで完了を待つ。
スクリプトが使えない場合も経過時間と確認済みの回数を引き継ぎ、同じ間隔で以下を確認する。

- `gh` では `gh pr checks <PR-URL> --json name,bucket,link,workflow` と `gh pr view <PR-URL> --json reviews` を別々に実行する。
  未解決スレッドは `../../address-pr-comments/references/github-review-thread-commands.md` の取得手順を使う。
- コネクタでは `get_pr_info` で対象 SHA を確認し、`get_commit_combined_status` と `fetch_commit_workflow_runs`、必要に応じて `fetch_workflow_run_jobs` を併せて確認する。
  `list_pull_request_reviews` と `list_pull_request_review_threads` で AI review と未解決スレッドを確認する。

取得できない項目は未確認とし、成功や0件として扱わない。
CI の一部しか確認できない場合は、不足分の確認をユーザーに依頼し、取得できた項目の調査は続ける。

## Inspect Checks

レビューコメントより先に CI を調査する。

- pass と skipped の check は、記録済みの non-blocking state として扱う。
- `ci/circleci: test` は無視し、`gh-fix-ci` には委譲しない。この check は、すべての件数、pending の待機、失敗した check の要約から除外する。
- GitHub Actions の失敗は `gh-fix-ci` に委譲する。
  委譲できない場合は `gh run view <run-id> --log-failed` または利用可能なコネクタで失敗ログを取得し、同じ承認条件で修正する。
- `gh-fix-ci` で調査できない外部 check の失敗は、URL とともに報告する。

## Integrate Follow-Up Lanes

- CI failure と対応可能なレビューコメントを別々の lane に分ける。
- レビューコメントは `address-pr-comments` に委譲する。ローカルの Skill が利用できない場合は `gh-address-comments` に委譲する。
- review lane 自身が PR description を更新しなかった場合は、書き戻し完了を宣言する前に `update-pr-description` を別の lane として実行する。
- 並列化は、別々の worktree、別々の session、または重複しない file set を使う場合にだけ行う。
- 1つの working tree でファイルが重複する場合は、作業を直列化する。
- 各 follow-up lane は、push と GitHub writeback の前にユーザーの確認を得る。
- review lane が既に commit、push、PR description の更新、返信、thread の解決まで行っている場合は、その結果を記録し、それらの side effect を繰り返さない。

## Push Remaining Fixes

`commit-changes` がローカル commit を作成し、ユーザーが push を確認した後、review lane 以外で残っている commit にだけ使う。

`../../open-pr/references/github-operations.md` の「push と反映確認」に従い、`git push` 後に対象 PR への反映を確認する。
