@../.codex/AGENTS.md

## sandbox の excludedCommands

`~/.claude/settings.json` の `sandbox.excludedCommands` に載っているコマンドは、
パイプ・リダイレクト・env 前置・`cd ... &&` などを付けると除外が外れるので、コマンド単体の素の形で実行する。

`gh *` が除外対象でも、複合コマンドやスクリプト内の失敗だけで `gh` を利用不可と判断しない。
必要な読み取りを `gh` 単独で試してから判断する。
