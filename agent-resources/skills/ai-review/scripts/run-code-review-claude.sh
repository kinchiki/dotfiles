#!/usr/bin/env bash
# Independent review via Claude Code on the selected code diff.
# Prints the review body and a trust verdict. Exit 0 only when TRUSTED.
# Exit 7 marks a reviewer that self-blocked although its local inspection succeeded.
# Requires jq to verify that the reviewer actually read the patch.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/code-review-target.sh"
# shellcheck source=review-models.sh
source "$SCRIPT_DIR/review-models.sh"

BASE_SEEN=false
REVIEW_CONTEXT=""
RISK="medium"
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
    --risk)
      (($# >= 2)) || { echo "error: --risk requires a value" >&2; exit 2; }
      RISK="$2"
      shift 2
      ;;
    *)
      echo "error: unexpected argument: $1" >&2
      exit 2
      ;;
  esac
done

review_model_for claude "$RISK" || { echo "error: --risk must be medium or high" >&2; exit 2; }
CLAUDE_REVIEW_MODEL="${CLAUDE_REVIEW_MODEL:-$REVIEW_DEFAULT_MODEL}"
CLAUDE_REVIEW_EFFORT="${CLAUDE_REVIEW_EFFORT:-$REVIEW_DEFAULT_EFFORT}"
source "$SCRIPT_DIR/review-trust.sh"
source "$SCRIPT_DIR/code-review-prompt.sh"

prepare_code_review_target || exit $?

REVIEW_DIR="$(mktemp -d "${TMPDIR:-/tmp}/claude-review.XXXXXX")"
CLAUDE_REVIEW_OUT="$REVIEW_DIR/review.md"
CLAUDE_REVIEW_EVENTS="$REVIEW_DIR/review.jsonl"
CLAUDE_REVIEW_ERR="$REVIEW_DIR/review.err"

cleanup() {
  rm -rf "$REVIEW_DIR"
}
trap cleanup EXIT

if ! command -v claude >/dev/null 2>&1; then
  echo 'BLOCKED: required reviewer CLI is unavailable: claude; check PATH and access to ~/.local/bin/claude' >&2
  exit 127
fi

# inspection の検証に jq を使うため、実行前に存在を確認して原因の分かる形で停止する。
if ! command -v jq >/dev/null 2>&1; then
  echo "BLOCKED: jq is required to verify the reviewer's local inspection" >&2
  exit 2
fi

if [[ "${CLAUDE_REVIEW_CONSENT:-}" != "yes" ]]; then
  echo "BLOCKED: set CLAUDE_REVIEW_CONSENT=yes for a user-invoked review to send the selected diff to Claude Code"
  exit 5
fi

REVIEW_PROMPT="$(code_review_prompt)" || exit 4

# --restricted と dontAsk を組み合わせ、読み取り専用の組み込みコマンドに限定する。
DISABLE_TELEMETRY=1 claude -p \
  --restricted \
  --no-session-persistence \
  --tools "Read,Grep,Glob,Bash" \
  --strict-mcp-config \
  --model "$CLAUDE_REVIEW_MODEL" \
  --effort "$CLAUDE_REVIEW_EFFORT" \
  --permission-mode dontAsk \
  --output-format stream-json \
  --verbose \
  "$REVIEW_PROMPT" >| "$CLAUDE_REVIEW_EVENTS" 2>| "$CLAUDE_REVIEW_ERR"
CLAUDE_RC=$?

if [[ "$CLAUDE_RC" -eq 126 || "$CLAUDE_RC" -eq 127 ]]; then
  [[ -s "$CLAUDE_REVIEW_ERR" ]] && cat "$CLAUDE_REVIEW_ERR" >&2
  echo "BLOCKED: reviewer CLI could not be executed: claude (status $CLAUDE_RC)" >&2
  exit "$CLAUDE_RC"
fi

echo "Claude Code exit=$CLAUDE_RC"

if ! jq -s -r '[.[] | select(.type == "result") | .result // empty] | last // empty' \
  "$CLAUDE_REVIEW_EVENTS" >| "$CLAUDE_REVIEW_OUT" 2>/dev/null; then
  echo "UNTRUSTED: invalid Claude event stream"
  review_retry_notice
  [[ -s "$CLAUDE_REVIEW_ERR" ]] && { echo "----- stderr -----"; cat "$CLAUDE_REVIEW_ERR"; }
  exit 4
fi

# Bash tool の結果には数値の exit code が無いため、非エラーの tool_result を成功として扱う。
# ステージ済みだけの変更では `git diff --cached` に patch が出て後続の `git diff` は空になるため、
# 最後の呼び出しに絞らず、要求した差分コマンドのいずれかが patch と対象 path を返したことを確認する。
DIFF_INSPECTED=false
if jq -s -e \
  --arg path "$INSPECTION_PATH" \
  --arg diff_command "$REVIEW_DIFF_COMMAND" \
  'def result_text:
    if type == "string" then .
    elif type == "array" then [.[]? | select(.type == "text") | .text] | join("\n")
    else "" end;
  [
    .[]
    | select(.type == "assistant")
    | .message.content[]?
    | select(.type == "tool_use" and .name == "Bash")
    | select((.input.command // "") | contains($diff_command))
    | .id
  ] as $ids
  | any(
    .[];
    .type == "user"
    and any(
      .message.content[]?;
      .type == "tool_result"
      and ((.is_error // false) | not)
      and (.tool_use_id as $id | any($ids[]; . == $id))
      and ((.content | result_text) as $text
        | ($text | contains("diff --git")) and ($text | contains($path)))
    )
  )' \
  "$CLAUDE_REVIEW_EVENTS" >/dev/null 2>&1; then
  DIFF_INSPECTED=true
fi

finish_code_review "$CLAUDE_RC" "$CLAUDE_REVIEW_OUT" "$CLAUDE_REVIEW_ERR" "$DIFF_INSPECTED"
