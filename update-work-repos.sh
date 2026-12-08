#!/bin/bash

# 引数を探索の起点にし、省略時は ~/src/work を使う。
work_dir=${1:-"$HOME/src/work"}
[[ "$work_dir" == /* ]] || work_dir="$PWD/$work_dir"
printf '対象ディレクトリ %s\n' "$work_dir"
cd -P -- "$work_dir" || exit 1

failures=()

# 起点の配下を3階層目まで探索する。Git が標準入力を使えるよう探索結果は FD 3 で読む。
while IFS= read -r -d '' -u 3 dir; do
  [[ -e "$dir/.git" ]] || continue

  # origin のデフォルトが main または master なら優先し、それ以外は main の有無で決める。
  default_ref=$(git -C "$dir" symbolic-ref --quiet refs/remotes/origin/HEAD)
  case "$default_ref" in
    refs/remotes/origin/main|refs/remotes/origin/master)
      branch=${default_ref##*/}
      ;;
    *)
      if git -C "$dir" show-ref --verify --quiet refs/heads/main ||
        git -C "$dir" show-ref --verify --quiet refs/remotes/origin/main; then
        branch=main
      else
        branch=master
      fi
      ;;
  esac

  printf '\n[%s]\n' "$dir"
  if ! git -C "$dir" switch "$branch"; then
    printf '%s: %s に切り替えられなかったためスキップします。\n' "$dir" "$branch" >&2
    failures+=("$dir (git switch)")
    continue
  fi

  # fetch で削除済みブランチの追跡参照も整理し、取り込むコミットがなければ pull を省略する。
  if ! git -C "$dir" fetch --prune; then
    failures+=("$dir (git fetch --prune)")
    continue
  fi

  if git -C "$dir" merge-base --is-ancestor '@{upstream}' HEAD 2>/dev/null; then
    continue
  fi

  git -C "$dir" pull || failures+=("$dir (git pull)")
done 3< <(find "$PWD" -mindepth 1 -maxdepth 3 -type d \( -name .git -prune -o -print0 \))

# 全件の処理後に、失敗したリポジトリとコマンドをまとめて表示する。
if (( ${#failures[@]} > 0 )); then
  printf '\n失敗したリポジトリ\n'
  printf '  %s\n' "${failures[@]}"
fi
