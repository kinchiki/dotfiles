# Reviewer Policy

## Reviewer

- 作成者と別系統の reviewer を使う。Codex が作成した場合は Claude Code、Claude Code が作成した場合は Codex CLI、その他の AI が作成した場合は作成者と異なる利用可能な reviewer を使う。
- 同じ系統の別 session や別 model は独立 reviewer にしない。ユーザーが同じ系統を指定した場合は、独立レビューにならないことを説明して停止する。
- advisory review では、検証する既存案があればその案の作成者を、既存案がなければ呼び出し元の AI を作成者とする。review packet の作成や要約は作成者を変えない。

## Risk

- auth、billing、permission、データ削除、migration、security、本番データ、広範な refactor、影響範囲不明に当たる対象は `--risk high` を渡す。advisory review では、判断の対象がこれに当たる場合に high とする。
- それ以外は `--risk medium` を渡す。
- model と effort の既定値は wrapper が risk から決める。

## Run

### Codex から Claude Code

macOS の通常・統合ターミナルでユーザーが保護された wrapper を起動し、Codex は同じターンで結果を待つ。
Codex のシェルから Claude を直接起動しない。
通常運用では実行コードと結果を保護するため、`~/.codex-review/` を Codex の書き込み対象に含めない。
Git の事前検査はサブモジュール内の設定や検査後の変更を防げないため、信頼できる作業ツリーと Git 設定でのみ実行する。

1. 初回と実行側の更新時だけ、ユーザーが信頼できる dotfiles の変更を確認し、レビュー実行中でないときにターミナルで `~/src/dotfiles/agent-resources/skills/ai-review/scripts/install-claude-review.sh` を実行する。
   実行コード、モデル定義、プロンプトと判定に必要な資料を `~/.codex-review/ai-review/` にコピーする。
   未配置・差異がある場合は自動同期せず、更新が必要なファイルを報告する。
   `install-claude-review.sh --diff` で配置済みファイルとの差分を確認できる。
2. Codex は対象 repo のルートから次のいずれかで依頼を作る。
   code は必要な場合だけ `--base <ref>` と `--context '<要件>'` を追加する。
   plan と advisory は wrapper と同じ資料を用意する。

```bash
scripts=~/src/dotfiles/agent-resources/skills/ai-review/scripts
"$scripts/prepare-claude-review.sh" code medium
"$scripts/prepare-claude-review.sh" plan high --prompt-file "<packet file>" --inspect-file "<absolute snapshot path>"
"$scripts/prepare-claude-review.sh" advisory medium --prompt-file "<packet file>" --packet-only
```

3. 対象、risk、送信する資料と関連コードを Claude が調査することを説明し、出力されたコマンドをそのまま、作業中にユーザーの注意を引ける通知で提示する。
   ユーザーはコマンドの末尾に `--model <model>` と `--effort <effort>` を追加できる。
   省略した項目には risk の既定値を使う。
   回収結果の `Claude review model=... effort=...` に、Claude CLI に渡した値が出る。
   ユーザーがターミナルでコマンドを1回実行することを送信同意とする。
   Codex のファイル・通信制限は適用されないため、信頼できる repo でのみ使い、機密資料を含む場合は停止する。
   ID は依頼内容に対応するが、作業ツリーや snapshot の内容は固定しないため、実行中に編集しない。
4. 返信を待たずに `~/src/dotfiles/agent-resources/skills/ai-review/scripts/wait-claude-review.sh <ID>` を起動し、同じターンで終了まで待つ。
   起動待ちは10分、開始検出から完了待ちは30分、確認間隔は5秒とする。
   完了したら出力と終了コードを wrapper の結果として扱う。
   中断や待機期限切れ（exit 124）では reviewer を起動し直さず、同じ ID で待機・回収だけを再開できる。
   再レビューの承認後は新しい依頼を作る。

依頼は `/private/tmp/ai-review-<ID>.json`、結果と診断は `~/.codex-review/results/<ID>/` に残る。
チケット本文などが含まれ得るため、不要になった資料はユーザーが削除する。
結果ディレクトリは二重起動防止を兼ねるため、削除時は先に対応する依頼を削除する。

### Claude Code から Codex

Codex reviewer は、Claude Code の `sandbox.excludedCommands` と `permissions.allow` に一致させるため、次の形のまま単体コマンドで実行する。
環境変数の前置、パイプ、リダイレクト、`&&`、`tee`、コマンド置換を付けず、パスを展開しない。

```bash
~/.claude/skills/ai-review/scripts/run-code-review-codex.sh --risk medium
~/.claude/skills/ai-review/scripts/run-plan-review-codex.sh --repo "<absolute repo path>" --prompt-file "<packet file>" --inspect-file "<file in repo>" --risk medium
```

### 共通事項

- plan review と advisory review は `run-plan-review-*.sh` を使う。
- `--inspect-file` には、`--repo` 内にあるレビュー対象のテキストファイルを絶対パスで渡す。wrapper は reviewer にこのファイルを読ませ、ローカルファイルを読めたことの証拠にする。
- 提供資料だけの advisory review に限り、`--inspect-file` の代わりに `--packet-only` を渡す。
- `BLOCKED: nested sandbox-exec` が返った場合は、Codex CLI の起動前に停止したことが明確な場合に限り、単体コマンドに直して1回だけ起動する。
- 結果を調べるときは、Codex reviewer の wrapper に `--keep-temp` を付け、表示された一時ディレクトリの `review.err` と `review.jsonl` を読む。

## Trust

- 通常の `TRUSTED` は reviewer の実行と対象の読み取り証跡を確認したことを示す。
  `--packet-only` では、資料を入力して reviewer が正常終了し、有効な信頼宣言を返したことを示す。
  各 finding の妥当性は対象のコードや資料に照らして評価する。
  `TRUSTED` でも一部が未確認のことがある。本文の未確認の項目を自分で確かめ、残るものは結果に示す。
- `UNTRUSTED`、または exit 7（読み取りに成功したのに reviewer が自己申告で停止した）の場合は、自動で再実行しない。結果と原因を示し、同じ reviewer を再実行するかユーザーに確認する。承認された場合だけ1回再実行する。
- `BLOCKED` の場合は、原因を報告して停止する。
- reviewer の severity はそのまま保持し、対応要否は `change-necessity-policy.md` で別に判断する。採否と作業の停止条件は呼び出し元の workflow に従う。
