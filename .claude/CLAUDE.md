@../.codex/AGENTS.md

## sandbox の excludedCommands

`~/.claude/settings.json` の `sandbox.excludedCommands` に載っているコマンドは、
パイプ・リダイレクト・env 前置・`cd ... &&` などを付けると除外が外れるので、コマンド単体の素の形で実行する。

`gh *` が除外対象でも、複合コマンドやスクリプト内の失敗だけで `gh` を利用不可と判断しない。
必要な読み取りを `gh` 単独で試してから判断する。

スキルの例がパイプや変数代入を使っていても、`gh` は単独で実行し、出力を読んで判断する。
`gh stack submit` や `gh stack sync` のように push や PR 作成を含むコマンドでは、含まれる操作の事前確認も取る。
