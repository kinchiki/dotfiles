#!/usr/bin/env bash
# Independent review via Codex CLI on the selected code diff.
# Prints the review body and a trust verdict. Exit 0 only when TRUSTED.
# Exit 7 marks a reviewer that self-blocked although its local inspection succeeded.
# Requires jq to verify that the reviewer actually read the patch.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/code-review-target.sh"
# shellcheck source=review-models.sh
source "$SCRIPT_DIR/review-models.sh"

MODEL_FLAG=""
EFFORT_FLAG=""
RISK="medium"
KEEP_TEMP=false
BASE_SEEN=false
REVIEW_CONTEXT=""
while (($#)); do
  case "$1" in
    --context)
      [[ -z "$REVIEW_CONTEXT" && -n "${2:-}" && "$2" != --* ]] || { echo "error: --context requires one nonempty value" >&2; exit 2; }
      REVIEW_CONTEXT="$2"
      shift 2
      ;;
    --base)
      review_base_argument "$@" || exit $?
      shift 2
      ;;
    --model)
      (($# >= 2)) || { echo "error: --model requires a value" >&2; exit 2; }
      MODEL_FLAG="$2"
      shift 2
      ;;
    --effort)
      (($# >= 2)) || { echo "error: --effort requires a value" >&2; exit 2; }
      EFFORT_FLAG="$2"
      shift 2
      ;;
    --risk)
      (($# >= 2)) || { echo "error: --risk requires a value" >&2; exit 2; }
      RISK="$2"
      shift 2
      ;;
    --keep-temp)
      KEEP_TEMP=true
      shift
      ;;
    *)
      echo "error: unexpected argument: $1" >&2
      exit 2
      ;;
  esac
done

review_model_for codex "$RISK" || { echo "error: --risk must be medium or high" >&2; exit 2; }
prepare_code_review_target || exit $?

REVIEW_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-review.XXXXXX")"
REVIEW_OUT="$REVIEW_DIR/review.md"
REVIEW_JSON="$REVIEW_DIR/review.jsonl"
REVIEW_ERR="$REVIEW_DIR/review.err"
CODEX_REVIEW_MODEL="${MODEL_FLAG:-${CODEX_REVIEW_MODEL:-$REVIEW_DEFAULT_MODEL}}"
CODEX_REVIEW_EFFORT="${EFFORT_FLAG:-${CODEX_REVIEW_EFFORT:-$REVIEW_DEFAULT_EFFORT}}"
source "$SCRIPT_DIR/review-trust.sh"
source "$SCRIPT_DIR/code-review-prompt.sh"

cleanup() {
  if [[ "$KEEP_TEMP" == false ]]; then
    rm -rf "$REVIEW_DIR"
  else
    echo "review artifacts: $REVIEW_DIR" >&2
  fi
}
trap cleanup EXIT

if ! command -v codex >/dev/null 2>&1; then
  echo "BLOCKED: required reviewer CLI is unavailable: codex" >&2
  exit 127
fi

# inspection の検証に jq を使うため、実行前に存在を確認して原因の分かる形で停止する。
if ! command -v jq >/dev/null 2>&1; then
  echo "BLOCKED: jq is required to verify the reviewer's local inspection" >&2
  exit 2
fi

REVIEW_PROMPT="$(code_review_prompt)" || exit 4

# review サブコマンドは独自の出力契約を使えない。exec に対象と契約を渡す。
# --ignore-user-config でも認証方式を維持するため keyring を明示する。
if [[ "$(uname -s)" == "Darwin" ]] && ! /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true >/dev/null 2>&1; then
  echo "BLOCKED: nested sandbox-exec is unavailable; invoke ~/.claude/skills/ai-review/scripts/run-code-review-codex.sh as a single command with no env prefix and no pipe so it matches sandbox.excludedCommands" >&2
  exit 6
fi
codex exec \
  --ignore-user-config \
  -c cli_auth_credentials_store="keyring" \
  --sandbox read-only \
  --model "$CODEX_REVIEW_MODEL" \
  -c "model_reasoning_effort=\"$CODEX_REVIEW_EFFORT\"" \
  --json \
  -o "$REVIEW_OUT" \
  "$REVIEW_PROMPT" >| "$REVIEW_JSON" 2>| "$REVIEW_ERR"
CODEX_RC=$?

if [[ "$CODEX_RC" -eq 126 || "$CODEX_RC" -eq 127 ]]; then
  [[ -s "$REVIEW_ERR" ]] && cat "$REVIEW_ERR" >&2
  echo "BLOCKED: reviewer CLI could not be executed: codex (status $CODEX_RC)" >&2
  exit "$CODEX_RC"
fi

CMD_EXEC="$(grep -c '"type":"command_execution"' "$REVIEW_JSON" 2>/dev/null || true)"
CMD_EXEC="${CMD_EXEC:-0}"

echo "Codex exit=$CODEX_RC ; command_execution=$CMD_EXEC"

# 差分を exit 0 で読んだ command_execution があるかを確認する。
# jq が無い場合や証拠が無い場合は未検証のままにし、自己申告停止を通常の UNTRUSTED へ倒す。
# `git diff --name-only` や `--stat` だけでは patch を読んだ証拠にならないため、
# 要求した `git diff` コマンドであること、出力に `diff --git` と対象 path が含まれることを要求する。
DIFF_INSPECTED=false
if jq -e \
  --arg path "$INSPECTION_PATH" \
  --arg diff_command "$REVIEW_DIFF_COMMAND" \
  'select(
    .type == "item.completed"
    and .item.type == "command_execution"
    and .item.exit_code == 0
    and (.item.command | contains($diff_command))
    and ((.item.aggregated_output // "") | contains("diff --git"))
    and ((.item.aggregated_output // "") | contains($path))
  )' \
  "$REVIEW_JSON" >/dev/null 2>&1; then
  DIFF_INSPECTED=true
fi

finish_code_review "$CODEX_RC" "$REVIEW_OUT" "$REVIEW_ERR" "$DIFF_INSPECTED"
