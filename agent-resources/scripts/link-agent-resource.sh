#!/usr/bin/env bash
# agent-resources の skill / agent definition を各ツール用ディレクトリへ symlink で公開し、検証する。
# 既に正しい symlink は保持し、別物が置かれているパスは置き換えずに失敗する。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

die() {
  echo "error: $*" >&2
  exit 2
}

ensure_symlink() {
  local path="$1"
  local target="$2"

  if [[ -L "$path" ]]; then
    local current
    current="$(readlink "$path")"
    [[ "$current" == "$target" ]] || die "${path#$ROOT/} points to $current; expected $target"
  elif [[ -e "$path" ]]; then
    die "${path#$ROOT/} exists and is not the intended symlink"
  else
    ln -s "$target" "$path"
  fi

  [[ -e "$path" ]] || die "${path#$ROOT/} is a broken symlink"
  echo "symlink ok: ${path#$ROOT/} -> $target"
}

link_skill() {
  local name="$1"
  local target="../../agent-resources/skills/$name"

  ensure_symlink "$ROOT/.agents/skills/$name" "$target"
  ensure_symlink "$ROOT/.claude/skills/$name" "$target"
  "$ROOT/agent-resources/skills/scripts/validate-agent-skills.sh" "$ROOT/agent-resources/skills/$name"
}

link_agent() {
  local name="$1"
  local dir="agent-resources/agents/$name"

  [[ -f "$ROOT/$dir/codex.toml" ]] || die "missing $dir/codex.toml"
  ensure_symlink "$ROOT/.agents/agents/$name.md" "../../$dir/$name.md"
  ensure_symlink "$ROOT/.claude/agents/$name.md" "../../$dir/$name.md"
  ensure_symlink "$ROOT/.codex/agents/$name.toml" "../../$dir/codex.toml"
}

[[ "$#" -gt 0 ]] || die "usage: ${0##*/} <skill-or-agent-name>..."

for name in "$@"; do
  [[ "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "name must be lowercase hyphen-case: $name"

  if [[ -f "$ROOT/agent-resources/skills/$name/SKILL.md" ]]; then
    link_skill "$name"
  elif [[ -f "$ROOT/agent-resources/agents/$name/$name.md" ]]; then
    link_agent "$name"
  else
    die "no skill or agent definition named $name under agent-resources/"
  fi
done
