# 入力の解決

Step 1 で入力種別を判定し、計画に必要な内容を取得または抽出するときに使う。

## 入力種別

入力を次のいずれかに分類する。

- Linear issue
- GitHub issue / PR
- その他のタスク管理ツールのチケット
- ユーザー依頼

Linear または GitHub の認識形式に一致する場合はチケットとして扱う。
一致しない場合はユーザー依頼として扱う。

## 認識形式

Linear は次の形式を認識する。

- `ENG-123`
- `ABC-45`
- `https://linear.app/<team>/issue/ENG-123/...`

GitHub は次の形式を認識する。

- `https://github.com/owner/repo/issues/123`
- `https://github.com/owner/repo/pull/123`
- `owner/repo#123`
- current repo が明らかな場合の `#123`

## チケットの取得

プランの書き込み先は、入力元のチケットにする。

Linear では `../../write-ticket/references/tracker-linear.md` に従い、本文とコメントを読み、要件に関係する親チケット、子チケット、project / milestone を確認する。

Codex では GitHub コネクタで Issue は `fetch_issue`、PR は `get_pr_info` から取得する。
どちらも `fetch_issue_comments` で会話を取得し、PR の labels は `fetch_issue` で補う。
コネクタで取得できない場合は不足情報を明示し、通常ターミナルでの取得をユーザーに依頼する。

Claude Code では `gh` CLI を優先する。

```bash
gh issue view <number> --repo <owner/repo> --comments
gh pr view <number> --repo <owner/repo> --comments
```

Claude Code で `gh` が使えない場合は、ToolSearch で GitHub MCP の read tool を探す。
title、body、body に記載された各 URL、comments、labels、linked issues / PRs、完了条件を確認する。

その他のタスク管理ツールでは利用可能な connector、API、または CLI を使い、本文、discussion、関連チケット、完了条件を取得する。

## ユーザー依頼の抽出

依頼文と会話 context を情報源として次を抽出する。

- 依頼された変更
- 対象領域
- 明示された制約
- 推定した完了条件
- 前提と未解決事項

依頼が別 skill、local file、または repo 内概念を指す場合は、Step 2 で該当ファイルとコードベースを調査する。
抽出した内容から `../../write-ticket/SKILL.md` に従ってチケットを作り、以降はそのチケットに書く。

## 入力要約と完了条件

依頼が明確ならそのまま調査へ進む。
解釈が分かれる場合は、調査の前提を短く示す。
明示された完了条件を優先し、ユーザー依頼では観測可能な完了状態を推定して区別する。

入力が薄い、矛盾している、または完了条件が不足する場合は、その gap を扱う先を次のように分ける。

- 対象の特定、完了条件、明らかな矛盾など、決まらないと調査を始められない gap は、この時点でユーザーへ確認する。
- 複数の選択肢があり、設計と一緒に決めるべき gap は、Step 2 で `decisions.md` に従って扱う。
