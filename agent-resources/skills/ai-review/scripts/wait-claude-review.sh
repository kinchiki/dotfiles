#!/bin/bash
set -euo pipefail
[[ $# == 1 && $1 =~ ^[a-f0-9]{64}$ ]] || { echo 'Usage: wait-claude-review.sh ID' >&2; exit 2; }
out="$HOME/.codex-review/results/$1"

wait_for() {
  local start=$SECONDS
  while [[ ! -e $1 ]]; do
    if (( SECONDS - start >= $2 )); then
      echo "BLOCKED: timeout waiting for $3; resume wait with ID $4 (do not restart)" >&2
      exit 124
    fi
    sleep 5
  done
}
wait_for "$out" "${REVIEW_START_TIMEOUT:-600}" start "$1"
echo 'Review started'
wait_for "$out/done.json" "${REVIEW_FINISH_TIMEOUT:-1800}" completion "$1"
status=$(jq -er --arg id "$1" 'select(.id == $id) | .exit | numbers | select(. >= 0 and . <= 255 and . == floor)' "$out/done.json") || {
  echo 'UNTRUSTED: invalid completion record' >&2; exit 4;
}
echo "Review exit=$status"
cat "$out/review.md"
cat "$out/error.log" >&2
exit "$status"
