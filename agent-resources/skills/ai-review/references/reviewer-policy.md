# Reviewer Policy

## Reviewer

- 作成者と別系統の reviewer を使う。Codex が作成した場合は Claude Code、Claude Code が作成した場合は Codex CLI、その他の AI が作成した場合は作成者と異なる利用可能な reviewer を使う。
- 同じ系統の別 session や別 model は独立 reviewer にしない。ユーザーが同じ系統を指定した場合は、独立レビューにならないことを説明して停止する。
- advisory review では、検証する既存案があればその案の作成者を、既存案がなければ呼び出し元の AI を作成者とする。review packet の作成や要約は作成者を変えない。

## Risk

- auth、billing、permission、データ削除、migration、security、本番データ、広範な refactor、影響範囲不明に当たる対象は `--risk high` を渡す。advisory review では、判断の対象がこれに当たる場合に high とする。
- それ以外は `--risk medium` を渡す。
- model と effort は wrapper が risk から決める。

## Run

Codex から Claude reviewer を起動するときは、dotfiles 内の wrapper を使う。
`local-development` ではログインシェルを起動しないため、ネイティブ版の `claude` と Homebrew の `git`・`jq` が見つかるよう `PATH` を渡す。
コードレビューは対象 repository のルートから起動する。
スキルの起動を送信同意として扱い、ユーザーへ追加の確認を求めない。

```bash
PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH" CLAUDE_REVIEW_CONSENT=yes ~/src/dotfiles/agent-resources/skills/ai-review/scripts/run-code-review-claude.sh --risk medium
PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH" CLAUDE_REVIEW_CONSENT=yes ~/src/dotfiles/agent-resources/skills/ai-review/scripts/run-plan-review-claude.sh --repo "<absolute repo path>" --prompt-file "<packet file>" --inspect-file "<file in repo>" --risk medium
```

`local-development` では `~/.local/bin` と `~/.local/share/claude/versions` の読み取り許可を使って、起動用 symlink とリンク先にアクセスする。
権限設定を変更したら、更新されたプロファイルで新しいセッションを開始する。

Codex reviewer は、Claude Code の `sandbox.excludedCommands` と `permissions.allow` に一致させるため、次の形のまま単体コマンドで実行する。
環境変数の前置、パイプ、リダイレクト、`&&`、`tee`、コマンド置換を付けず、パスを展開しない。

```bash
~/.claude/skills/ai-review/scripts/run-code-review-codex.sh --risk medium
~/.claude/skills/ai-review/scripts/run-plan-review-codex.sh --repo "<absolute repo path>" --prompt-file "<packet file>" --inspect-file "<file in repo>" --risk medium
```

- plan review と advisory review は `run-plan-review-*.sh` を使う。
- `--inspect-file` には、`--repo` 内にあるレビュー対象のテキストファイルを絶対パスで渡す。wrapper は reviewer にこのファイルを読ませ、ローカルファイルを読めたことの証拠にする。
- 提供資料だけの advisory review に限り、`--inspect-file` の代わりに `--packet-only` を渡す。
- `BLOCKED: nested sandbox-exec` が返った場合は、コマンド形を直して1回だけ再実行する。
- 結果を調べるときは、Claude code review 以外の wrapper に `--keep-temp` を付け、表示された一時ディレクトリの `review.err` と `review.jsonl` を読む。

## Trust

- 通常の `TRUSTED` は reviewer の実行と対象の読み取り証跡を確認したことを示す。
  `--packet-only` では、資料を入力して reviewer が正常終了し、有効な信頼宣言を返したことを示す。
  各 finding の妥当性は対象のコードや資料に照らして評価する。
- `UNTRUSTED`、または exit 7（読み取りに成功したのに reviewer が自己申告で停止した）の場合は、自動で再実行しない。結果と原因を示し、同じ reviewer を再実行するかユーザーに確認する。承認された場合だけ1回再実行する。
- `BLOCKED` の場合は、原因を報告して停止する。
- reviewer の severity はそのまま保持し、対応要否は `change-necessity-policy.md` で別に判断する。採否と作業の停止条件は呼び出し元の workflow に従う。
