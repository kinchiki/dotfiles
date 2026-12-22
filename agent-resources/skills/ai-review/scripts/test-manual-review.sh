#!/bin/bash
set -euo pipefail
scripts=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=review-models.sh
source "$scripts/review-models.sh"
root=$(mktemp -d /private/tmp/manual-review.XXXXXXXX)
requests=()
cleanup() {
  rm -rf "$root"
  for file in "${requests[@]}"; do rm -f "$file"; done
}
trap cleanup EXIT
export HOME="$root/home"
mkdir -p "$HOME/.local/bin" "$root/test repo"
"$scripts/install-claude-review.sh"
cd "$root/test repo"
git init -q
echo old > target
git add target
git -c user.name=Test -c user.email=test@example.org commit -qm base
echo new > target
git config log.showSignature true
cat > "$HOME/.local/bin/claude" <<'FAKE'
#!/bin/bash
[[ $(git config --bool log.showSignature) == false ]] || exit 1
echo started >> "$HOME/calls"
printf '%s\n' "$@" > "$HOME/argv"
if [[ -e "$HOME/fail" ]]; then exit 42; fi
if [[ -e "$HOME/plan" ]]; then
  cat >/dev/null
  jq -nc --arg file "$PWD/target" '{type:"assistant",message:{content:[{type:"tool_use",id:"1",name:"Read",input:{file_path:$file}}]}}'
else
  jq -nc --arg cmd "git diff $(git rev-parse HEAD) --" '{type:"assistant",message:{content:[{type:"tool_use",id:"1",name:"Bash",input:{command:$cmd}}]}}'
fi
echo '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"1","content":"diff --git a/target b/target"}]}}'
echo '{"type":"result","result":"REVIEW_TRUST: TRUSTED"}'
FAKE
chmod +x "$HOME/.local/bin/claude"
prepare() {
  cmd=$("$scripts/prepare-claude-review.sh" "$@")
  id=$(echo "$cmd" | cut -d' ' -f2)
  request="/private/tmp/ai-review-$id.json"
  requests+=("$request")
  out="$HOME/.codex-review/results/$id"
}
run_host() { "$HOME/.codex-review/ai-review/scripts/review.sh" "$id" "$PWD" "$@"; }
collect() { "$scripts/wait-claude-review.sh" "$id"; }
expect() {
  local want=$1 rc=0
  shift
  "$@" > "$root/log" 2>&1 || rc=$?
  if [[ $rc != "$want" ]]; then cat "$root/log"; echo "expected $want, got $rc"; exit 1; fi
}
check_settings() {
  [[ $(grep -x -A1 -- '--model' "$HOME/argv" | tail -n 1) == "$1" ]]
  [[ $(grep -x -A1 -- '--effort' "$HOME/argv" | tail -n 1) == "$2" ]]
  grep -Fxq "Claude review model=$1 effort=$2" "$out/review.md"
}
# shellcheck disable=SC2016
prepare code medium --base HEAD --context '$(touch unexpected)'
REVIEW_START_TIMEOUT=0 expect 124 collect
expect 2 run_host --model --effort low
expect 2 run_host --effort high --effort low
[[ ! -e "$out" ]]
collect > "$root/collected" &
waiter=$!
sleep 1
CLAUDE_REVIEW_MODEL=ignored CLAUDE_REVIEW_EFFORT=ignored expect 0 run_host
wait "$waiter"
review_model_for claude medium
check_settings "$REVIEW_DEFAULT_MODEL" "$REVIEW_DEFAULT_EFFORT"
grep -qx TRUSTED "$root/collected"
expect 0 collect
grep -qx TRUSTED "$root/log"
expect 2 run_host
[[ ! -e unexpected && $(wc -l < "$HOME/calls") -eq 1 ]]
echo 'PASS: code, timeout, duplicate start'
prepare code high
expect 0 run_host --model custom-model --effort low
check_settings custom-model low
touch "$HOME/plan"
prepare plan high --prompt-file "$PWD/target" --inspect-file "$PWD/target"
expect 0 run_host --model custom-model
review_model_for claude high
check_settings custom-model "$REVIEW_DEFAULT_EFFORT"
expect 0 collect
prepare advisory medium --prompt-file "$PWD/target" --packet-only
expect 0 run_host --effort low
review_model_for claude medium
check_settings "$REVIEW_DEFAULT_MODEL" low
expect 0 collect
expect 2 "$scripts/prepare-claude-review.sh" plan medium --prompt-file target --packet-only
echo 'PASS: model and effort overrides for code, plan, and advisory'
prepare code medium
echo changed >> "$request"
expect 2 run_host
expect 2 collect
echo '{"id":"wrong","exit":0}' > "$out/done.json"
expect 4 collect
prepare code medium
mkdir "$out"
REVIEW_FINISH_TIMEOUT=0 expect 124 collect
echo 'PASS: changed input, wrong result, completion timeout'
touch "$HOME/fail"
prepare code medium
expect 4 run_host
expect 4 collect
git config diff.external false
prepare code medium
expect 2 run_host
expect 2 collect
[[ $(wc -l < "$HOME/calls") -eq 5 ]]
echo 'PASS: reviewer failure and unsafe Git configuration'
echo changed >> "$HOME/.codex-review/ai-review/scripts/review-models.sh"
expect 2 "$scripts/prepare-claude-review.sh" code medium
echo changed >> "$HOME/.codex-review/ai-review/scripts/review-trust.sh"
rm "$HOME/.codex-review/ai-review/scripts/code-review-target.sh"
expect 2 "$scripts/install-claude-review.sh" --diff
grep -q "^+++ scripts/code-review-target.sh" "$root/log"
grep -q 'review-models.sh' "$root/log"
grep -q 'review-trust.sh' "$root/log"
grep -qx -- '-changed' "$root/log"
expect 2 "$scripts/install-claude-review.sh" --check
"$scripts/install-claude-review.sh"
expect 0 "$scripts/install-claude-review.sh" --check
echo 'PASS: outdated files, preview and update'
