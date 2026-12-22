#!/bin/bash -p
set -euo pipefail
umask 077
export PATH=/opt/homebrew/bin:/usr/bin:/bin
[[ $# -ge 2 && $1 =~ ^[a-f0-9]{64}$ && $2 == /* ]] || {
  echo 'Usage: review.sh ID /absolute/repo [--model MODEL] [--effort EFFORT]' >&2
  exit 2
}
id=$1
repo=$2
shift 2
model='' effort=''
while (($#)); do
  case "$1" in
    --model|--effort) option=${1#--} ;;
    *) echo "error: unexpected argument: $1" >&2; exit 2 ;;
  esac
  [[ -z ${!option} && -n ${2:-} && $2 != -* ]] || {
    echo "error: $1 requires one nonempty value" >&2
    exit 2
  }
  printf -v "$option" '%s' "$2"
  shift 2
done
scripts=$(cd -P "$(dirname "$0")" && pwd -P)
# shellcheck source=review-models.sh
source "$scripts/review-models.sh"
file="/private/tmp/ai-review-$id.json"
out="$HOME/.codex-review/results/$id"
mkdir -p "$HOME/.codex-review/results"
mkdir "$out" || { echo 'BLOCKED: cannot claim request (already started?)' >&2; exit 2; }

finish() {
  local status=$?
  printf '{"id":"%s","exit":%d}\n' "$id" "$status" > "$out/done.tmp"
  mv "$out/done.tmp" "$out/done.json"
  printf 'Review exit=%d. Results: %s\n' "$status" "$out"
}
trap finish EXIT
echo "Starting review $id"
exec 3>&1
run() {
  [[ -f $file && ! -L $file && -O $file ]] || { echo 'BLOCKED: invalid request file' >&2; exit 2; }
  local request digest mode risk base context inspect
  request=$(cat "$file")
  digest=$(printf '%s' "$request" | /usr/bin/shasum -a 256 | cut -d' ' -f1)
  [[ $digest == "$id" ]] || { echo 'BLOCKED: request changed' >&2; exit 2; }
  cd -P "$repo"
  [[ $(pwd -P) == "$repo" && $(jq -er .repo <<< "$request") == "$repo" && ( -d .git || -f .git ) ]] || {
    echo 'BLOCKED: wrong repository' >&2; exit 2;
  }
  mode=$(jq -er .mode <<< "$request")
  risk=$(jq -er .risk <<< "$request")
  review_model_for claude "$risk" || { echo 'BLOCKED: invalid risk' >&2; exit 2; }
  model=${model:-$REVIEW_DEFAULT_MODEL}
  effort=${effort:-$REVIEW_DEFAULT_EFFORT}
  echo "Claude review: $mode ($risk) $repo" >&3
  local args=(--risk "$risk") wrapper
  case "$mode" in
    code)
      wrapper=run-code-review-claude.sh
      base=$(jq -r .base <<< "$request")
      context=$(jq -r .context <<< "$request")
      if [[ -n $base ]]; then
        [[ $base =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]] || { echo 'BLOCKED: invalid SHA' >&2; exit 2; }
        args+=(--base "$base")
      fi
      if [[ -n $context ]]; then args+=(--context "$context"); fi
      ;;
    plan|advisory)
      wrapper=run-plan-review-claude.sh
      jq -erj .packet <<< "$request" > "$out/packet.md"
      args+=(--repo "$repo" --prompt-file "$out/packet.md")
      inspect=$(jq -r .inspect <<< "$request")
      if [[ $mode == advisory && -z $inspect ]]; then
        args+=(--packet-only)
      else
        args+=(--inspect-file "$inspect")
      fi
      ;;
    *) echo 'BLOCKED: invalid mode' >&2; exit 2 ;;
  esac
  local clean_env=(/usr/bin/env -i HOME="$HOME" USER="$USER" LOGNAME="$LOGNAME" PATH="$HOME/.local/bin:$PATH" \
    CLAUDE_REVIEW_MODEL="$model" CLAUDE_REVIEW_EFFORT="$effort" \
    CLAUDE_REVIEW_CONSENT=yes GIT_CONFIG_COUNT=3 GIT_CONFIG_KEY_0=core.fsmonitor GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1=/dev/null \
    GIT_CONFIG_KEY_2=log.showSignature GIT_CONFIG_VALUE_2=false)
  # Git の読み取りでも外部プログラムを起動する設定がある。
  local rc=0
  "${clean_env[@]}" git config --includes --name-only --get-regexp \
    '^(diff\.external|diff\..*\.(command|textconv)|filter\..*\.(process|clean|smudge))$' >/dev/null || rc=$?
  if (( rc != 1 )); then
    echo 'BLOCKED: external Git diff/filter configured or cannot inspect Git configuration' >&2
    exit 2
  fi
  printf 'Claude review model=%q effort=%q\n' "$model" "$effort"
  "${clean_env[@]}" "$scripts/$wrapper" "${args[@]}" 3>&-
}
run > "$out/review.md" 2> "$out/error.log"
