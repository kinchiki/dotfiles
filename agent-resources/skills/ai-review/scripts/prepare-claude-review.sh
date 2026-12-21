#!/bin/bash
set -euo pipefail
umask 077

die() { echo "error: $*" >&2; exit 2; }
mode=${1:-}
risk=${2:-}
[[ $risk == medium || $risk == high ]] || die 'expected <code|plan|advisory> <medium|high> [options]'
shift 2
"$(dirname "$0")/install-claude-review.sh" --check
repo=$(pwd -P)
[[ $(git rev-parse --show-toplevel) == "$repo" ]] || die 'run from repository root'
base='' context='' packet=/dev/null inspect=''
case "$mode" in
  code)
    while (($#)); do
      case "$1" in
        --base)
          [[ -z $base && -n ${2:-} && $2 != --* ]] || die 'invalid --base'
          base=$(git rev-parse --verify --end-of-options "${2}^{commit}") || die 'invalid base'
          ;;
        --context)
          [[ -z $context && -n ${2:-} && $2 != --* ]] || die 'invalid --context'
          context=$2
          ;;
        *) die "unexpected argument: $1" ;;
      esac
      shift 2
    done
    ;;
  plan|advisory)
    [[ ${1:-} == --prompt-file && -f ${2:-} && -s $2 ]] || die 'expected --prompt-file <file>'
    packet=$2
    shift 2
    if [[ $mode == advisory && $# == 1 && $1 == --packet-only ]]; then
      :
    elif [[ $# == 2 && $1 == --inspect-file && $2 == /* && -f $2 ]]; then
      inspect=$(realpath "$2")
      [[ $inspect == "$repo/"* ]] || die 'inspection outside repository'
    else
      die 'expected --inspect-file <absolute path> or --packet-only (advisory only)'
    fi
    ;;
  *) die 'invalid mode' ;;
esac

request=$(jq -nc --arg nonce "$(/usr/bin/uuidgen)" --arg repo "$repo" --arg mode "$mode" \
  --arg risk "$risk" --arg base "$base" --arg context "$context" --arg inspect "$inspect" \
  --rawfile packet "$packet" '{ $nonce, $repo, $mode, $risk, $base, $context, $inspect, $packet }')
id=$(printf '%s' "$request" | /usr/bin/shasum -a 256 | cut -d' ' -f1)
set -C
printf '%s' "$request" > "/private/tmp/ai-review-$id.json"
printf '%q %s %q\n' "$HOME/.codex-review/ai-review/scripts/review.sh" "$id" "$repo"
