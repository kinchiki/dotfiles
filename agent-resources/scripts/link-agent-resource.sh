#!/usr/bin/env bash
# agent-resources の skill / agent definition を各ツール用ディレクトリへ symlink で公開し、検証する。
# 既に正しい symlink は保持し、別物が置かれているパスは置き換えずに失敗する。
# 最後に全定義の公開漏れとリンク切れを検査する。--check は検査だけを行い、何も書き込まない。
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

# 改名・削除で残ったリンク切れと、片方のツールにだけ公開された定義を検出する。
check_links() {
  local failed=0 dir link path name

  for dir in .agents/skills .claude/skills .agents/agents .claude/agents .codex/agents; do
    for link in "$ROOT/$dir"/*; do
      if [[ -L "$link" && ! -e "$link" ]]; then
        echo "broken symlink: ${link#$ROOT/} -> $(readlink "$link")" >&2
        failed=1
      fi
    done
  done

  for path in "$ROOT"/agent-resources/skills/*/SKILL.md; do
    [[ -f "$path" ]] || continue
    # Git 管理から除外したローカル専用の定義は、公開を必須としない。
    git -C "$ROOT" check-ignore -q "$(dirname "$path")" && continue
    name="$(basename "$(dirname "$path")")"
    for dir in .agents/skills .claude/skills; do
      check_published "$dir/$name" "$(dirname "$path")" || failed=1
    done
  done

  for path in "$ROOT"/agent-resources/agents/*/codex.toml; do
    [[ -f "$path" ]] || continue
    name="$(basename "$(dirname "$path")")"
    for dir in .agents/agents .claude/agents; do
      check_published "$dir/$name.md" "$(dirname "$path")/$name.md" || failed=1
    done
    check_published ".codex/agents/$name.toml" "$path" || failed=1
  done

  [[ "$failed" -eq 0 ]] || return 1
  echo "all public symlinks ok"
}

check_published() {
  # リンク切れは check_links が別に報告する。
  [[ -L "$ROOT/$1" && ! -e "$ROOT/$1" ]] && return 1
  [[ "$ROOT/$1" -ef "$2" ]] && return 0
  echo "not published: $1" >&2
  return 1
}

[[ "$#" -gt 0 ]] || die "usage: ${0##*/} --check | <skill-or-agent-name>..."

if [[ "$1" == "--check" ]]; then
  [[ "$#" -eq 1 ]] || die "--check takes no names"
  check_links
  exit
fi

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

check_links
