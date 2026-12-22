# AGENTS.md

このリポジトリ（`~/src/dotfiles`）固有の指示。全リポジトリ共通のグローバル guardrails は
`.codex/AGENTS.md` を正本とし、ホームの `~/.claude/CLAUDE.md` などから別途読み込まれる。

## このリポジトリについて

dotfiles 管理リポジトリ。`install.sh` がリポジトリ内のファイルをホームディレクトリへ symlink する。

- ルート直下の dot ファイルは `~/` 直下へ、dot ディレクトリ配下のファイル/symlink は個別に `~/` 配下へリンクされる。
- グローバル guardrails の正本は `.codex/AGENTS.md`。`.claude/CLAUDE.md`（`@../.codex/AGENTS.md` を import）と `.copilot/copilot-instructions.md`（symlink）がこれを参照する。
- ルートの `CLAUDE.md`/`AGENTS.md`（このファイル）は `.` 始まりでないためホームへはリンクされず、このリポジトリで作業するときだけ効く。

## agent / skill 定義

agent・skill 定義の実体は `agent-resources/` に置き、各ツール用ディレクトリ（`.agents`/`.claude`/`.codex`）から symlink で公開する。

- Skill: `agent-resources/skills/<name>/SKILL.md`。公開先は `.agents/skills/<name>` と `.claude/skills/<name>`。
- Agent: `agent-resources/agents/<name>/<name>.md`（canonical。Claude Code サブエージェントの frontmatter を兼ねる）と `codex.toml`。公開先は `.agents/agents/<name>.md`・`.claude/agents/<name>.md`（canonical へ）と `.codex/agents/<name>.toml`（`codex.toml` へ）。
- `codex.toml` の `developer_instructions` は `~/.agents/agents/<name>.md` を読んで従わせる短い指示だけにし、契約本文を複製しない。
- `<name>` は小文字英数字とハイフンだけにする。
- skill の frontmatter は `agent-resources/skills/scripts/quick_validate.py` が許可するキーだけを使う。`scripts/` には `*.sh` だけを置く。
- skill・agent の本文は日本語の常体で、通常の段落は1文1行で書く。

作成・更新したら `agent-resources/scripts/link-agent-resource.sh <name>` を実行し、公開 symlink の作成と検証を行う。
改名・削除したときは、`.agents`・`.claude`・`.codex` に残る旧名の symlink も同じ変更で削除する。
いずれの場合も、コミット前に `agent-resources/scripts/link-agent-resource.sh --check` が成功することを確認する。
同じ検査を pre-commit フックでも実行する。正本は `git-hooks/pre-commit` で、`install.sh` が `.git/hooks` へコピーするため、変更後は `install.sh` を再実行する。
Claude Code の sandbox では `.claude/skills`・`.claude/agents` に書き込めないため、symlink の新規作成が必要なときはこのコマンドの実行をユーザーに依頼する。

## 調査ルール
OpenAI API、ChatGPT、Codex、OpenAI SDK、OpenAI製品の仕様を調べる場合は、必ず `openaiDeveloperDocs` MCP を最初に使用する。

Docs MCP で必要な情報を取得できない場合に限り、OpenAI 公式ドメインへの直接アクセスを使用する。
