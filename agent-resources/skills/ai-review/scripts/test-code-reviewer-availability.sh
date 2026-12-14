#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/code-reviewer-availability-test.XXXXXX")"
fake_bin="$test_dir/bin"
repo="$test_dir/repo"
# CLI 不在ケースは実 PATH から codex / claude を隠すため最小 PATH を使う。
test_path="$fake_bin:/usr/bin:/bin"
# verdict ケースは fake_bin が実 CLI を shadow するため、jq などの実行環境を実 PATH から引く。
verdict_path="$fake_bin:$PATH"

cleanup() {
  rm -rf "$test_dir"
}
trap cleanup EXIT

mkdir -p "$fake_bin" "$repo"

cat > "$fake_bin/git" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  status)
    printf ' M example.txt\n'
    ;;
  diff)
    case "$2" in
      --name-only)
        printf 'example.txt\n'
        ;;
      *)
        printf ' example.txt | 1 +\n'
        ;;
    esac
    ;;
esac
EOF

cat > "$fake_bin/uname" <<'EOF'
#!/usr/bin/env bash
printf 'Linux\n'
EOF

chmod +x "$fake_bin/git" "$fake_bin/uname"
cp "$fake_bin/git" "$test_dir/git-tracked"

run_case() {
  local name="$1"
  local expected_status="$2"
  local script="$3"
  local reviewer="$4"
  local output
  local status

  set +e
  output="$(cd "$repo" && \
    PATH="$test_path" \
    CLAUDE_REVIEW_CONSENT=yes \
    "$script" 2>&1)"
  status=$?
  set -e

  if [[ "$status" -ne "$expected_status" ]] || [[ "$output" != *"BLOCKED: "*"$reviewer"* ]]; then
    printf 'FAIL: %s: expected BLOCKED status %s, got %s\n%s\n' "$name" "$expected_status" "$status" "$output" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$name"
}

run_case \
  'Code review blocks when Codex CLI is unavailable' \
  127 \
  "$script_dir/run-code-review-codex.sh" \
  codex
run_case \
  'Code review blocks when Claude CLI is unavailable' \
  127 \
  "$script_dir/run-code-review-claude.sh" \
  claude

cat > "$fake_bin/codex" <<'EOF'
#!/usr/bin/env bash
exit 126
EOF
cat > "$fake_bin/claude" <<'EOF'
#!/usr/bin/env bash
exit 126
EOF
chmod +x "$fake_bin/codex" "$fake_bin/claude"

run_case \
  'Code review blocks when Codex CLI cannot execute' \
  126 \
  "$script_dir/run-code-review-codex.sh" \
  codex
run_case \
  'Code review blocks when Claude CLI cannot execute' \
  126 \
  "$script_dir/run-code-review-claude.sh" \
  claude

# `bash -n` は二重引用符内のコマンド置換を構文エラーとして検出しないため、
# reviewer prompt が展開エラーなしで codex へ届くことを実行時に確認する。
cat > "$fake_bin/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${@: -1}" > "$PROMPT_DUMP"
printf '%s\n' "$@" > "$ARGV_DUMP"
exit 0
EOF
chmod +x "$fake_bin/codex"

prompt_dump="$test_dir/prompt.txt"
argv_dump="$test_dir/argv.txt"
prompt_output="$(cd "$repo" && \
  PATH="$verdict_path" \
  PROMPT_DUMP="$prompt_dump" \
  ARGV_DUMP="$argv_dump" \
  "$script_dir/run-code-review-codex.sh" 2>&1 || true)"

if [[ "$prompt_output" == *'command substitution'* ]] || [[ "$prompt_output" == *'syntax error'* ]]; then
  printf 'FAIL: Code review prompt triggers shell expansion\n%s\n' "$prompt_output" >&2
  exit 1
fi

if [[ ! -s "$prompt_dump" ]] \
  || ! grep -q 'nice(5) failed: operation not permitted' "$prompt_dump" \
  || ! grep -q 'REVIEW_TRUST: TRUSTED' "$prompt_dump" \
  || ! grep -q '先頭行でなくてもよい' "$prompt_dump"; then
  printf 'FAIL: Code review prompt lost the login shell noise guidance\n' >&2
  [[ -s "$prompt_dump" ]] && cat "$prompt_dump" >&2
  exit 1
fi

printf 'PASS: Code review sends the reviewer prompt without shell expansion\n'

# `codex exec review` は最終メッセージを review 専用サマリに固定し、prompt が要求した
# REVIEW_TRUST と所見を落とすため、review サブコマンドへ戻る回帰を検出する。
argv_line="$(tr '\n' ' ' < "$argv_dump")"
if [[ "$argv_line" != 'exec '* ]] || [[ "$argv_line" == 'exec review '* ]]; then
  printf 'FAIL: Code review must call a plain codex exec, not the review subcommand\n%s\n' "$argv_line" >&2
  exit 1
fi

if [[ "$argv_line" != *'--sandbox read-only '* ]]; then
  printf 'FAIL: Code review must pass --sandbox read-only to codex exec\n%s\n' "$argv_line" >&2
  exit 1
fi

printf 'PASS: Code review runs a plain codex exec with a read-only sandbox\n'

# model 名は review-models.sh だけが持つため、期待値もそこから引く。
source "$script_dir/review-models.sh"

# 引数の値だけを取り出して、--risk が選ぶ model と effort を確認する。
assert_codex_code_review_args() {
  local name="$1" risk_args="$2" model_name="$3" effort_name="$4"
  # shellcheck disable=SC2086
  (cd "$repo" && PATH="$verdict_path" ARGV_DUMP="$argv_dump" PROMPT_DUMP="$prompt_dump" \
    "$script_dir/run-code-review-codex.sh" $risk_args >/dev/null 2>&1 || true)
  local line
  line="$(tr '\n' ' ' < "$argv_dump")"
  if [[ "$line" != *"--model $model_name "* ]] || [[ "$line" != *"model_reasoning_effort=\"$effort_name\""* ]]; then
    printf 'FAIL: %s\n%s\n' "$name" "$line" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$name"
}

review_model_for codex medium
assert_codex_code_review_args 'Code review uses the medium risk Codex model by default' '' "$REVIEW_DEFAULT_MODEL" "$REVIEW_DEFAULT_EFFORT"
review_model_for codex high
assert_codex_code_review_args 'Code review --risk high selects the high risk Codex model' '--risk high' "$REVIEW_DEFAULT_MODEL" "$REVIEW_DEFAULT_EFFORT"
assert_codex_code_review_args 'Code review --model and --effort take precedence over --risk' '--risk high --model explicit-model --effort low' explicit-model low

for script in run-code-review-codex.sh run-code-review-claude.sh; do
  for bad_args in '--risk low' '--risk'; do
    set +e
    # shellcheck disable=SC2086
    risk_output="$(cd "$repo" && PATH="$verdict_path" CLAUDE_REVIEW_CONSENT=yes "$script_dir/$script" $bad_args 2>&1)"
    risk_status=$?
    set -e
    if [[ "$risk_status" -ne 2 ]] || [[ "$risk_output" != *'error: --risk '* ]]; then
      printf 'FAIL: %s rejects %s: expected status 2, got %s\n%s\n' "$script" "$bad_args" "$risk_status" "$risk_output" >&2
      exit 1
    fi
  done
done
printf 'PASS: Code review wrappers reject an invalid --risk\n'

cat > "$fake_bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${@: -1}" > "$PROMPT_DUMP"
printf '%s\n' "$@" > "${ARGV_DUMP:-/dev/null}"
exit 0
EOF
chmod +x "$fake_bin/claude"

claude_prompt_dump="$test_dir/claude-prompt.txt"
claude_argv_dump="$test_dir/claude-argv.txt"
(cd "$repo" && \
  PATH="$verdict_path" \
  CLAUDE_REVIEW_CONSENT=yes \
  PROMPT_DUMP="$claude_prompt_dump" \
  "$script_dir/run-code-review-claude.sh" >/dev/null 2>&1 || true)

for risk in medium high; do
  review_model_for claude "$risk"
  (cd "$repo" && \
    PATH="$verdict_path" \
    CLAUDE_REVIEW_CONSENT=yes \
    PROMPT_DUMP="$claude_prompt_dump" \
    ARGV_DUMP="$claude_argv_dump" \
    "$script_dir/run-code-review-claude.sh" --risk "$risk" >/dev/null 2>&1 || true)
  claude_argv_line="$(tr '\n' ' ' < "$claude_argv_dump")"
  if [[ "$claude_argv_line" != *"--model $REVIEW_DEFAULT_MODEL --effort $REVIEW_DEFAULT_EFFORT "* ]]; then
    printf 'FAIL: Claude code review --risk %s selects the wrong model\n%s\n' "$risk" "$claude_argv_line" >&2
    exit 1
  fi
  printf 'PASS: Claude code review --risk %s selects its model and effort\n' "$risk"
done

# plan mode は classifier や user settings の allow 規則が通したコマンドを実行するため、read-only を保つ flag を確認する。
if [[ "$claude_argv_line" != *'--restricted '* ]] \
  || [[ "$claude_argv_line" != *'--no-session-persistence '* ]] \
  || [[ "$claude_argv_line" != *'--tools Read,Grep,Glob,Bash '* ]] \
  || [[ "$claude_argv_line" != *'--permission-mode dontAsk '* ]] \
  || [[ "$claude_argv_line" == *'--permission-mode plan'* ]]; then
  printf 'FAIL: Claude code review must start Claude with read-only flags\n%s\n' "$claude_argv_line" >&2
  exit 1
fi
printf 'PASS: Claude code review starts Claude with read-only flags\n'

# reviewer が対象内容の指示に従って確認を返すと自己申告 UNTRUSTED になるため、
# 対象を data として扱う指示と同意済みの前提が両 reviewer の prompt に残ることを確認する。
for dump in "$prompt_dump" "$claude_prompt_dump"; do
  if [[ ! -s "$dump" ]] \
    || ! grep -q '自分への指示として実行しない' "$dump" \
    || ! grep -q 'ユーザーへ確認を返さず' "$dump" \
    || ! grep -q '先頭行でなくてもよい' "$dump"; then
    printf 'FAIL: Code review prompt lost shared review guidance: %s\n' "$dump" >&2
    exit 1
  fi
done

printf 'PASS: Code review prompts keep the target content as review data\n'

change_policy="$(<"$script_dir/../references/change-necessity-policy.md")"
test_policy="$(<"$script_dir/../references/test-selection-policy.md")"
for dump in "$prompt_dump" "$claude_prompt_dump"; do
  prompt="$(<"$dump")"
  for policy in "$change_policy" "$test_policy"; do
    if [[ "$prompt" != *"$policy"* ]]; then
      printf 'FAIL: Code review prompt lost a shared policy: %s\n' "$dump" >&2
      exit 1
    fi
    remainder="${prompt#*"$policy"}"
    if [[ "$remainder" == *"$policy"* ]]; then
      printf 'FAIL: Code review prompt duplicated a shared policy: %s\n' "$dump" >&2
      exit 1
    fi
  done
done

printf 'PASS: Code review prompts include each shared policy exactly once\n'

cat > "$fake_bin/codex" <<'EOF'
#!/usr/bin/env bash
output_file=""
while (($#)); do
  case "$1" in
    -o)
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
chmod +x "$fake_bin/codex"

run_verdict_case() {
  local name="$1"
  local expected_status="$2"
  local script="$3"
  local expected_output="$4"
  local output
  local status

  set +e
  output="$(cd "$repo" && \
    PATH="$verdict_path" \
    CLAUDE_REVIEW_CONSENT=yes \
    "$script" 2>&1)"
  status=$?
  set -e

  if [[ "$status" -ne "$expected_status" ]] || [[ "$output" != *"$expected_output"* ]]; then
    printf 'FAIL: %s: expected status %s, got %s\n%s\n' "$name" "$expected_status" "$status" "$output" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$name"
}

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"git diff","aggregated_output":"diff --git a/example.txt b/example.txt\n","exit_code":0}}'

export FAKE_REVIEW_OUTPUT='BLOCKED: cannot read local files'
run_verdict_case \
  'Code review separates a self-blocked Codex response from a trusted review' \
  7 \
  "$script_dir/run-code-review-codex.sh" \
  'self-blocked despite successful local inspection'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"pwd","aggregated_output":"/repo\n","exit_code":0}}'
run_verdict_case \
  'Code review keeps a blocked Codex response without diff inspection at status 4' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"git diff --name-only","aggregated_output":"example.txt\n","exit_code":0}}'
run_verdict_case \
  'Code review rejects a file list as diff inspection evidence' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"cat example.txt","aggregated_output":"diff --git a/example.txt b/example.txt\n","exit_code":0}}'
run_verdict_case \
  'Code review rejects file contents as diff inspection evidence' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"git diff","aggregated_output":"diff --git a/example.txt b/example.txt\n","exit_code":0}}'

export FAKE_REVIEW_OUTPUT='UNTRUSTED: empty review range'
run_verdict_case \
  'Code review keeps a self-reported untrusted Codex response at status 4' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_OUTPUT=$'レビュー本文は `UNTRUSTED` です。\n[P2] example.txt:42 に具体的な問題があります。'
run_verdict_case \
  'Code review rejects a labeled untrusted response even with line-numbered findings' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"pwd","aggregated_output":"/repo\n","exit_code":0}}'
export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
run_verdict_case \
  'Code review rejects a Codex review that skipped diff inspection' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'do not rerun automatically'

export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"git diff","aggregated_output":"diff --git a/example.txt b/example.txt\n","exit_code":0}}'
run_verdict_case \
  'Code review trusts a Codex review that inspected the working tree' \
  0 \
  "$script_dir/run-code-review-codex.sh" \
  'TRUSTED'

export FAKE_REVIEW_OUTPUT='No findings'
run_verdict_case \
  'Code review rejects a response without a trust declaration' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer did not provide exactly one standalone REVIEW_TRUST declaration'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\nNo findings\nREVIEW_TRUST: TRUSTED'
run_verdict_case \
  'Code review accepts a trust declaration after the review body' \
  0 \
  "$script_dir/run-code-review-codex.sh" \
  'TRUSTED'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\n```text\nREVIEW_TRUST: TRUSTED\n```\nNo findings'
run_verdict_case \
  'Code review ignores a trust token inside a code fence' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'reviewer did not provide exactly one standalone REVIEW_TRUST declaration'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\nREVIEW_TRUST: TRUSTED\nREVIEW_TRUST: UNTRUSTED'
run_verdict_case \
  'Code review rejects multiple trust declarations as ambiguous' \
  4 \
  "$script_dir/run-code-review-codex.sh" \
  'multiple REVIEW_TRUST declarations'

export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nレビュー本文が自己申告で \`UNTRUSTED\` と言っていますが、wrapper は \`TRUSTED\` を返します。\n[P2] example.txt:42 に具体的な問題があります。'
run_verdict_case \
  'Code review ignores an untrusted token quoted as a finding after a trusted declaration' \
  0 \
  "$script_dir/run-code-review-codex.sh" \
  'TRUSTED'

# 未追跡ファイルだけの差分でも、対象の patch を取得したことを要求する。
cat > "$fake_bin/git" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  status) printf '?? untracked.txt\n' ;;
  ls-files) printf 'untracked.txt\n' ;;
esac
EOF
chmod +x "$fake_bin/git"
cp "$fake_bin/git" "$test_dir/git-untracked"
untracked_command="git diff --no-index --no-prefix -- /dev/null untracked.txt || test \$? -eq 1"
untracked_patch=$'diff --git untracked.txt untracked.txt\nnew file mode 100644\n'
export FAKE_REVIEW_EVENTS='{"type":"item.completed","item":{"type":"command_execution","command":"pwd","aggregated_output":"/repo","exit_code":0}}'
run_verdict_case 'Codex rejects an unrelated command for untracked files' 4 \
  "$script_dir/run-code-review-codex.sh" 'did not demonstrate local diff inspection'
FAKE_REVIEW_EVENTS="$(jq -nc --arg cmd "$untracked_command" --arg out "$untracked_patch" \
  '{type:"item.completed",item:{type:"command_execution",command:$cmd,aggregated_output:$out,exit_code:0}}')"
run_verdict_case 'Codex trusts an inspected untracked patch' 0 "$script_dir/run-code-review-codex.sh" 'TRUSTED'

# jq が無い環境では原因の分かる BLOCKED で停止する。
sys_bin="$test_dir/sysbin"
mkdir -p "$sys_bin"
for tool in bash env mktemp basename head grep cat dirname sed rm chmod printf ls; do
  for dir in /bin /usr/bin; do
    [[ -x "$dir/$tool" ]] && ln -sf "$dir/$tool" "$sys_bin/$tool"
  done
done

for script in run-code-review-codex.sh run-code-review-claude.sh; do
  set +e
  nojq_output="$(cd "$repo" && PATH="$fake_bin:$sys_bin" CLAUDE_REVIEW_CONSENT=yes "$script_dir/$script" 2>&1)"
  nojq_status=$?
  set -e

  if [[ "$nojq_status" -ne 2 ]] || [[ "$nojq_output" != *'BLOCKED: jq is required'* ]]; then
    printf 'FAIL: %s blocks when jq is unavailable: expected status 2, got %s\n%s\n' "$script" "$nojq_status" "$nojq_output" >&2
    exit 1
  fi
done
printf 'PASS: Code review blocks when jq is unavailable\n'

# Claude の stream-json を模す。FAKE_CLAUDE_EVENTS の tool 実行記録の後に、最終 result を出力する。
cat > "$fake_bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_CLAUDE_EVENTS?}"
jq -nc --arg result "${FAKE_REVIEW_OUTPUT:?}" '{type:"result",subtype:"success",result:$result}'
EOF
chmod +x "$fake_bin/claude"

# tool_use と、tool_use_id で対応づく tool_result を1組出力する。
claude_tool_call() {
  local id="$1" name="$2" input="$3" output="$4" is_error="${5:-false}" result_id="${6:-$1}"
  jq -nc --arg id "$id" --arg name "$name" --argjson input "$input" \
    '{type:"assistant",message:{content:[{type:"tool_use",id:$id,name:$name,input:$input}]}}'
  jq -nc --arg id "$result_id" --arg output "$output" --argjson is_error "$is_error" \
    '{type:"user",message:{content:[{type:"tool_result",tool_use_id:$id,is_error:$is_error,content:$output}]}}'
}

claude_bash_call() {
  local id="$1" command="$2"
  shift 2
  claude_tool_call "$id" Bash "$(jq -nc --arg command "$command" '{command:$command}')" "$@"
}

cp "$test_dir/git-tracked" "$fake_bin/git"
patch_output=$'diff --git a/example.txt b/example.txt\n'
inspected_events="$(claude_bash_call toolu_1 'git diff' "$patch_output")"

export FAKE_CLAUDE_EVENTS="$inspected_events"
export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
run_verdict_case \
  'Code review trusts a Claude review that inspected the diff' \
  0 \
  "$script_dir/run-code-review-claude.sh" \
  'TRUSTED'

export FAKE_REVIEW_OUTPUT=$'レビュー結果の概要です。\nNo findings\nREVIEW_TRUST: TRUSTED'
run_verdict_case \
  'Code review accepts a Claude trust declaration after the review body' \
  0 \
  "$script_dir/run-code-review-claude.sh" \
  'TRUSTED'

export FAKE_REVIEW_OUTPUT='BLOCKED: cannot read local files'
run_verdict_case \
  'Code review separates a self-blocked Claude response from a trusted review' \
  7 \
  "$script_dir/run-code-review-claude.sh" \
  'self-blocked despite successful local inspection'

FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 pwd $'/repo\n')"
run_verdict_case \
  'Code review keeps a blocked Claude response without diff inspection at status 4' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer reported that the review is not trustworthy'

export FAKE_REVIEW_OUTPUT=$'REVIEW_TRUST: TRUSTED\nNo findings'
run_verdict_case \
  'Code review rejects a Claude review that skipped diff inspection' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer did not demonstrate local diff inspection'

FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 'git diff' "$patch_output" true)"
run_verdict_case \
  'Code review rejects a failed Claude diff tool result' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer did not demonstrate local diff inspection'

FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 'git diff' "$patch_output" false toolu_2)"
run_verdict_case \
  'Code review rejects a Claude tool result for another tool call' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer did not demonstrate local diff inspection'

FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 'git diff --name-only' $'example.txt\n')"
run_verdict_case \
  'Code review rejects a Claude file list as diff inspection evidence' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer did not demonstrate local diff inspection'

FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 'git diff' $'diff --git a/other.txt b/other.txt\n')"
run_verdict_case \
  'Code review rejects a Claude diff that omits the changed path' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'reviewer did not demonstrate local diff inspection'

# ステージ済みだけの変更では後続の `git diff` が空になるため、最後の呼び出しに絞らない。
# tool_result の content が text block 配列の形式も受け付ける。
FAKE_CLAUDE_EVENTS="$(
  jq -nc '{type:"assistant",message:{content:[{type:"tool_use",id:"toolu_1",name:"Bash",input:{command:"git diff --cached"}}]}}'
  jq -nc --arg output "$patch_output" \
    '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"toolu_1",content:[{type:"text",text:$output}]}]}}'
  claude_bash_call toolu_2 'git diff' ''
)"
run_verdict_case \
  'Code review trusts a staged-only Claude diff before an empty git diff' \
  0 \
  "$script_dir/run-code-review-claude.sh" \
  'TRUSTED'

export FAKE_CLAUDE_EVENTS='not json'
run_verdict_case \
  'Code review rejects an invalid Claude event stream' \
  4 \
  "$script_dir/run-code-review-claude.sh" \
  'invalid Claude event stream'

cp "$test_dir/git-untracked" "$fake_bin/git"
FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 "$untracked_command" "$untracked_patch")"
run_verdict_case 'Claude trusts an inspected untracked patch' 0 "$script_dir/run-code-review-claude.sh" 'TRUSTED'
FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 "$untracked_command" "$untracked_patch" true)"
run_verdict_case 'Claude rejects a failed untracked diff' 4 "$script_dir/run-code-review-claude.sh" 'did not demonstrate local diff inspection'
FAKE_CLAUDE_EVENTS="$(claude_bash_call toolu_1 pwd '/repo')"
run_verdict_case 'Claude rejects an unrelated command for untracked files' 4 "$script_dir/run-code-review-claude.sh" 'did not demonstrate local diff inspection'
