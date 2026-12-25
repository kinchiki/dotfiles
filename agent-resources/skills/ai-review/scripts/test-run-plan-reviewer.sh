#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
reviewer_script="$script_dir/run-plan-reviewer.sh"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/run-plan-reviewer-test.XXXXXX")"
fake_bin="$test_dir/bin"
repo="$test_dir/repo"
prompt_file="$test_dir/prompt.md"
original_path="$PATH"
test_path="$fake_bin:$original_path"

cleanup() {
  rm -rf "$test_dir"
}
trap cleanup EXIT

# 日本語・空白・単引用符を含むパスで、inspection コマンドのクォートを確かめる。
target="$repo/plans/it's 計画/target.txt"
mkdir -p "$fake_bin" "$(dirname "$target")"
printf 'local repository evidence\nsecond line\n' > "$target"
printf 'unrelated file\n' > "$repo/aaa-unrelated.txt"
printf 'Review the plan against target.txt.\n' > "$prompt_file"
printf '\n' >> "$prompt_file"
cat "$script_dir/../references/test-selection-policy.md" >> "$prompt_file"

cat > "$fake_bin/uname" <<'EOF'
#!/usr/bin/env bash
printf 'Linux\n'
EOF

cat > "$fake_bin/codex" <<'EOF'
#!/usr/bin/env bash
if [[ -n "${FAKE_REVIEWER_STATUS:-}" ]]; then
  exit "$FAKE_REVIEWER_STATUS"
fi
if [[ -n "${ARGV_DUMP:-}" ]]; then
  printf '%s\n' "$@" > "$ARGV_DUMP"
fi
if [[ -n "${PROMPT_DUMP:-}" ]]; then
  cat > "$PROMPT_DUMP"
fi
output_file=""
while (($#)); do
  case "$1" in
    --output-last-message)
      output_file="$2"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done
printf '%s\n' "${FAKE_REVIEW_OUTPUT:?}" > "$output_file"
printf '%s\n' "${FAKE_REVIEW_EVENTS:?}"
EOF

cat > "$fake_bin/claude" <<'EOF'
#!/usr/bin/env bash
if [[ -n "${FAKE_REVIEWER_STATUS:-}" ]]; then
  exit "$FAKE_REVIEWER_STATUS"
fi
if [[ -n "${ARGV_DUMP:-}" ]]; then
  printf '%s\n' "$@" > "$ARGV_DUMP"
fi
if [[ -n "${PROMPT_DUMP:-}" ]]; then
  cat > "$PROMPT_DUMP"
fi
printf '%s\n' "${FAKE_REVIEW_EVENTS:?}"
EOF

chmod +x "$fake_bin/uname" "$fake_bin/codex" "$fake_bin/claude"

inspection_command="sed -n '1,80p' '${target//"'"/"'\\''"}'"
inspection_output="$(sed -n '1,80p' "$target")"

run_case() {
  local name="$1"
  local expected_status="$2"
  local reviewer="$3"
  local expected_output="${4:-}"
  local output
  local status

  set +e
  output="$(PATH="$test_path" \
    CLAUDE_REVIEW_CONSENT=yes \
    "$reviewer_script" \
      --repo "$repo" \
      --reviewer "$reviewer" \
      --prompt-file "$prompt_file" \
      --inspect-file "$target" 2>&1)"
  status=$?
  set -e

  if [[ "$status" -ne "$expected_status" ]] || { [[ -n "$expected_output" ]] && [[ "$output" != *"$expected_output"* ]]; }; then
    printf 'FAIL: %s: expected status %s, got %s\n%s\n' "$name" "$expected_status" "$status" "$output" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$name"
}

mv "$fake_bin/codex" "$fake_bin/codex.disabled"
test_path="$fake_bin:/usr/bin:/bin"
run_case 'Plan review blocks when Codex CLI is unavailable' 127 codex 'BLOCKED:'
mv "$fake_bin/codex.disabled" "$fake_bin/codex"

mv "$fake_bin/claude" "$fake_bin/claude.disabled"
run_case 'Plan review blocks when Claude CLI is unavailable' 127 claude 'BLOCKED:'
mv "$fake_bin/claude.disabled" "$fake_bin/claude"
test_path="$fake_bin:$original_path"

export FAKE_REVIEWER_STATUS=126
run_case 'Plan review blocks when reviewer CLI is not executable' 126 codex 'BLOCKED:'
export FAKE_REVIEWER_STATUS=42
run_case 'Plan review keeps ordinary reviewer failures untrusted' 42 codex 'UNTRUSTED:'
export FAKE_REVIEWER_STATUS=7
run_case 'Plan review keeps a reviewer CLI status 7 out of the self-block code' 4 codex 'reviewer exited with status 7'
unset FAKE_REVIEWER_STATUS

export FAKE_REVIEW_OUTPUT='No findings'
export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"pwd","aggregated_output":"'"$repo"'\n","exit_code":0}}'
run_case 'Codex rejects an arbitrary command' 4 codex

export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\n[P2] 読み取りの証跡がない指摘'
run_case 'Codex keeps the review body without inspection evidence' 4 codex '[P2] 読み取りの証跡がない指摘'

export FAKE_REVIEW_OUTPUT='BLOCKED: cannot read local files'
export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"pwd","aggregated_output":"'"$repo"'\n","exit_code":0}}'
run_case 'Codex rejects a blocked final response without inspection' 4 codex 'reviewer reported that the review is not trustworthy'

FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg command "$inspection_command" \
  --arg output "$inspection_output" \
  '{type:"item.completed",item:{type:"command_execution",command:$command,aggregated_output:($output + "\n"),exit_code:0}}')"
run_case 'Codex separates a self-blocked response from unreadable files' 7 codex 'self-blocked despite successful local inspection'
run_case 'Codex keeps the review body when the reviewer self-blocks' 7 codex 'BLOCKED: cannot read local files'

export FAKE_REVIEW_OUTPUT='UNTRUSTED: empty review range'
run_case 'Codex keeps a self-reported untrusted response at status 4' 4 codex 'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_OUTPUT=$'信頼性: `UNTRUSTED`\n[P2] target.txt:7 に具体的な問題があります。'
run_case 'Codex rejects a labeled untrusted response with a line-numbered finding' 4 codex 'reviewer reported that the review is not trustworthy'
run_case 'Codex keeps the review body when the review is untrusted' 4 codex '[P2] target.txt:7 に具体的な問題があります。'

export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
export PROMPT_DUMP="$test_dir/codex-prompt.md"
run_case 'Codex trusts successful file inspection' 0 codex
unset PROMPT_DUMP
if [[ "$(<"$test_dir/codex-prompt.md")" != *"$inspection_command"* ]]; then
  printf 'FAIL: Codex prompt must require inspection of --inspect-file\n' >&2
  exit 1
fi
printf 'PASS: Codex prompt requires inspection of --inspect-file\n'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\nNo findings\nREVIEW_TRUST: TRUSTED'
run_case 'Codex accepts a trust declaration after the review body' 0 codex

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\n```text\nREVIEW_TRUST: TRUSTED\n```\nNo findings'
run_case 'Codex ignores a trust token inside a code fence' 4 codex 'did not provide exactly one standalone REVIEW_TRUST declaration'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\nREVIEW_TRUST: TRUSTED\nREVIEW_TRUST: UNTRUSTED'
run_case 'Codex rejects multiple trust declarations as ambiguous' 4 codex 'multiple REVIEW_TRUST declarations'

export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg command "$inspection_command" \
  --arg output "$inspection_output" \
  '{type:"item.completed",item:{type:"command_execution",command:$command,aggregated_output:("/Users/example/.zlogin:9: nice(5) failed: operation not permitted\n" + $output + "\n"),exit_code:0}}')"
run_case 'Codex trusts inspection output carrying login shell noise' 0 codex

export FAKE_REVIEW_EVENTS='{"type":"result","result":"No findings"}'
run_case 'Claude rejects a nonempty response without inspection' 4 claude

FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg file "$target" \
  '[
    {type:"assistant",message:{content:[{type:"tool_use",name:"Read",id:"read-1",input:{file_path:$file}}]}},
    {type:"user",message:{content:[{type:"tool_result",tool_use_id:"read-1",is_error:false,content:"local repository evidence"}]}},
    {type:"result",result:"レビュー結果の概要です。\nNo findings\nREVIEW_TRUST: TRUSTED"}
  ] | .[]')"
export PROMPT_DUMP="$test_dir/claude-prompt.md"
run_case 'Claude accepts a trust declaration after the review body' 0 claude
unset PROMPT_DUMP

FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg file "$target" \
  '[
    {type:"assistant",message:{content:[{type:"tool_use",name:"Read",id:"read-1",input:{file_path:$file}}]}},
    {type:"user",message:{content:[{type:"tool_result",tool_use_id:"read-1",is_error:false,content:"local repository evidence"}]}},
    {type:"result",result:"BLOCKED: cannot read local files"}
  ] | .[]')"
run_case 'Claude separates a self-blocked response from unreadable files' 7 claude 'self-blocked despite successful local inspection'

export FAKE_REVIEW_EVENTS='{"type":"result","result":"BLOCKED: cannot read local files"}'
run_case 'Claude rejects a blocked final response without inspection' 4 claude 'reviewer reported that the review is not trustworthy'

FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg file "$target" \
  '[
    {type:"assistant",message:{content:[{type:"tool_use",name:"Read",id:"read-1",input:{file_path:$file}}]}},
    {type:"user",message:{content:[{type:"tool_result",tool_use_id:"read-1",is_error:false,content:"local repository evidence"}]}},
    {type:"result",result:"UNTRUSTED: empty review range"}
  ] | .[]')"
run_case 'Claude keeps a self-reported untrusted response at status 4' 4 claude 'reviewer reported that the review is not trustworthy'

packet="$(<"$prompt_file")"
change_policy="$(<"$script_dir/../references/change-necessity-policy.md")"
test_policy="$(<"$script_dir/../references/test-selection-policy.md")"
for dump in "$test_dir/codex-prompt.md" "$test_dir/claude-prompt.md"; do
  prompt="$(<"$dump")"
  if [[ "$prompt" != *"$packet"* ]]; then
    printf 'FAIL: Plan review prompt lost the input packet: %s\n' "$dump" >&2
    exit 1
  fi
  for policy in "$change_policy" "$test_policy"; do
    if [[ "$prompt" != *"$policy"* ]]; then
      printf 'FAIL: Plan review prompt lost a shared policy: %s\n' "$dump" >&2
      exit 1
    fi
    remainder="${prompt#*"$policy"}"
    if [[ "$remainder" == *"$policy"* ]]; then
      printf 'FAIL: Plan review prompt duplicated a shared policy: %s\n' "$dump" >&2
      exit 1
    fi
  done
done

printf 'PASS: Plan review prompts preserve the packet and include each shared policy exactly once\n'

# model 名は review-models.sh だけが持つため、期待値もそこから引く。
source "$script_dir/review-models.sh"

export ARGV_DUMP="$test_dir/argv.txt"
export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
FAKE_REVIEW_EVENTS="$(jq -nc \
  --arg command "$inspection_command" \
  --arg output "$inspection_output" \
  '{type:"item.completed",item:{type:"command_execution",command:$command,aggregated_output:($output + "\n"),exit_code:0}}')"

run_risk_case() {
  local name="$1" reviewer="$2" model_name="$3" effort_name="$4"
  shift 4
  local line
  PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$reviewer_script" \
    --repo "$repo" --reviewer "$reviewer" --prompt-file "$prompt_file" --inspect-file "$target" "$@" >/dev/null 2>&1 || true
  line="$(tr '\n' ' ' < "$ARGV_DUMP")"
  if [[ "$line" != *"--model $model_name "* ]] || [[ "$line" != *"$effort_name"* ]]; then
    printf 'FAIL: %s\n%s\n' "$name" "$line" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$name"
}

for reviewer in codex claude; do
  review_model_for "$reviewer" medium
  run_risk_case "Plan review uses the medium risk $reviewer model by default" "$reviewer" "$REVIEW_DEFAULT_MODEL" "$REVIEW_DEFAULT_EFFORT"
  review_model_for "$reviewer" high
  run_risk_case "Plan review --risk high selects the high risk $reviewer model" "$reviewer" "$REVIEW_DEFAULT_MODEL" "$REVIEW_DEFAULT_EFFORT" --risk high
  run_risk_case "Plan review --model takes precedence over --risk for $reviewer" "$reviewer" explicit-model "$REVIEW_DEFAULT_EFFORT" --risk high --model explicit-model
done

# plan mode は classifier や user settings の allow 規則が通したコマンドを実行するため、read-only を保つ flag を確認する。
claude_argv="$(tr '\n' ' ' < "$ARGV_DUMP")"
if [[ "$claude_argv" != *'--restricted '* ]] \
  || [[ "$claude_argv" != *'--no-session-persistence '* ]] \
  || [[ "$claude_argv" != *'--tools Read,Grep,Glob,Bash '* ]] \
  || [[ "$claude_argv" != *'--permission-mode dontAsk '* ]] \
  || [[ "$claude_argv" == *'--permission-mode plan'* ]]; then
  printf 'FAIL: Plan review must start Claude with read-only flags\n%s\n' "$claude_argv" >&2
  exit 1
fi
printf 'PASS: Plan review starts Claude with read-only flags\n'

for bad_args in '--risk low' '--risk=low' '--risk' '--risk high --risk high'; do
  set +e
  # shellcheck disable=SC2086
  risk_output="$(PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$reviewer_script" \
    --repo "$repo" --reviewer codex --prompt-file "$prompt_file" --inspect-file "$target" $bad_args 2>&1)"
  risk_status=$?
  set -e
  if [[ "$risk_status" -ne 2 ]] || [[ "$risk_output" != *'error: '*'--risk'* ]]; then
    printf 'FAIL: Plan review rejects %s: expected status 2, got %s\n%s\n' "$bad_args" "$risk_status" "$risk_output" >&2
    exit 1
  fi
done
printf 'PASS: Plan review rejects an invalid or duplicate --risk\n'

outside_file="$test_dir/outside.txt"
printf 'outside\n' > "$outside_file"
printf '\0binary\n' > "$repo/binary.dat"
ln -s "$outside_file" "$repo/outside-link.txt"
for bad_args in "" "--inspect-file plans/target.txt" "--inspect-file $outside_file" "--inspect-file $repo/outside-link.txt" "--inspect-file $repo/missing.txt" "--inspect-file $repo/binary.dat"; do
  set +e
  # shellcheck disable=SC2086
  inspect_output="$(PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$reviewer_script" \
    --repo "$repo" --reviewer codex --prompt-file "$prompt_file" $bad_args 2>&1)"
  inspect_status=$?
  set -e
  if [[ "$inspect_status" -ne 2 ]] || [[ "$inspect_output" != *'error: '*'--inspect-file'* ]]; then
    printf 'FAIL: Plan review rejects inspect args [%s]: expected status 2, got %s\n%s\n' "$bad_args" "$inspect_status" "$inspect_output" >&2
    exit 1
  fi
done
printf 'PASS: Plan review rejects a missing, relative, outside, outside-linked, absent, or binary --inspect-file\n'

for reviewer in codex claude; do
  export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
  FAKE_REVIEW_EVENTS="$(jq -nc --arg result "$FAKE_REVIEW_OUTPUT" '{type:"result",result:$result}')"
  packet_review="$script_dir/run-plan-review-$reviewer.sh"
  output="$(PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$packet_review" \
    --repo "$repo" --prompt-file "$prompt_file" --packet-only)"
  [[ "$output" == *'提供資料のみ'* ]]
  status=0
  PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$packet_review" --repo "$repo" --prompt-file "$prompt_file" \
    --packet-only --inspect-file "$target" >/dev/null 2>&1 || status=$?
  [[ "$status" == 2 ]]
  export FAKE_REVIEW_OUTPUT='BLOCKED: insufficient evidence'
  FAKE_REVIEW_EVENTS="$(jq -nc --arg result "$FAKE_REVIEW_OUTPUT" '{type:"result",result:$result}')"
  status=0
  PATH="$test_path" CLAUDE_REVIEW_CONSENT=yes "$packet_review" --repo "$repo" --prompt-file "$prompt_file" \
    --packet-only >/dev/null 2>&1 || status=$?
  [[ "$status" == 4 ]]
  printf 'PASS: %s packet-only advisory review reports its scope and respects self-blocks\n' "$reviewer"
done
