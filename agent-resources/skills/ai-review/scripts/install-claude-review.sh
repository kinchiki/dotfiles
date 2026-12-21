#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
dest="$HOME/.codex-review/ai-review"
status=0
action=${1:-install}
case $action in
  install) mkdir -p "$dest/scripts" "$dest/references" ;;
  --check|--diff) ;;
  *) echo 'Usage: install-claude-review.sh [--check|--diff]' >&2; exit 2 ;;
esac

sync_files() {
  local mode=$1 file
  shift
  for file in "$@"; do
    if [[ $action != install ]]; then
      if ! cmp -s "$file" "$dest/$file"; then
        echo "BLOCKED: missing or outdated $dest/$file" >&2
        status=2
        if [[ $action == --diff ]]; then
          diff -uN "$dest/$file" "$file" || [[ $? == 1 ]]
        fi
      fi
    else
      install -m "$mode" "$file" "$dest/$file"
    fi
  done
}
sync_files 700 scripts/{review,run-code-review-claude,run-plan-review-claude,run-plan-reviewer}.sh
sync_files 600 scripts/{code-review-prompt,code-review-target,review-models,review-trust}.sh
sync_files 600 references/{change-necessity-policy,test-selection-policy,reviewer-output-contract}.md
exit "$status"
