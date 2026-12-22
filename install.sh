#!/bin/bash

# エラーにする
# -e コマンドが失敗したら止まる
# -u 未定義の変数でエラー
# -o パイプの途中の失敗を全体の失敗とする
set -euo pipefail

DOT_FILES_DIRECTORY="${HOME}/src/dotfiles"
cd "${DOT_FILES_DIRECTORY}"

echo "start making link..."
echo "===================="

# ==================== 設定 ====================

# symlink を張らないファイル
declare -a SKIP_FILES=(
  ".DS_Store"
  ".gitignore"
  ".claude/settings.local.json"
  # ホームの実設定を上書きせず、廃止した設定プロファイルも再リンクしない。
  ".codex/config.toml"
  ".codex/local-development.config.toml"
)

# symlink を張らないディレクトリ
declare -a SKIP_DIRS=(
  ".git"
  ".vscode"
  "archive"
)

# symlink を張らないパス要素（配下も除外）
declare -a SKIP_PATH_PARTS=(
  ".ai-local/plans"
  ".claude/plans"
  "worktrees"
)

# ディレクトリごと symlink を張るパス（ファイルを個別リンクする代わりにディレクトリをまるごとリンク）
declare -a SYMLINK_DIR_PATHS=(
  ".agents/agents"
  ".agents/skills"
  ".claude/agents"
  ".claude/skills"
  ".codex/agents"
)

# ==================== ヘルパー関数 ====================

# 値が配列に含まれているかチェック
contains_value() {
  local value="$1"
  shift
  local item
  for item in "$@"; do
    [ "$item" = "$value" ] && return 0
  done
  return 1
}

# ディレクトリをスキップすべきか判定
should_skip_dir() {
  contains_value "$1" "${SKIP_DIRS[@]}"
}

# ファイルをスキップすべきか判定
should_skip_file() {
  contains_value "$1" "${SKIP_FILES[@]}"
}

# パスをスキップすべきか判定
should_skip_path() {
  local path="/${1%/}/"
  local skip
  for skip in "${SKIP_PATH_PARTS[@]}"; do
    if [[ "$path" == *"/${skip}/"* ]]; then
      return 0
    fi
  done
  return 1
}

# ディレクトリごと symlink すべきパスか判定（またはその配下か）
should_symlink_dir_path() {
  local path="${1%/}"
  local sym
  for sym in "${SYMLINK_DIR_PATHS[@]}"; do
    if [[ "$path" == "$sym" || "$path" == "$sym/"* ]]; then
      return 0
    fi
  done
  return 1
}

# HOME 配下のパスは ~/ で表示する
format_home_path() {
  local path="$1"
  echo "${path//$HOME/~}"
}

# symlink を張る。既存の実ディレクトリは上書きしない。
link_path() {
  local source="$1"
  local target="$2"

  if [ -d "$target" ] && [ ! -L "$target" ]; then
    echo "skip existing directory: $(format_home_path "$target")"
    return
  fi

  ln -snf "$source" "$target"
  echo "$(format_home_path "$target")"$'\t'"-> $(format_home_path "$source")"
}

# find 用の除外条件。文字列に組み立てて未クォートで展開するとクォート文字が find にリテラルで渡り一致しないため、配列で持つ
declare -a FIND_SKIP_FILE_CONDITIONS=()
for skip in "${SKIP_FILES[@]}"; do
  FIND_SKIP_FILE_CONDITIONS+=(! -name "${skip}")
done

declare -a FIND_SKIP_DIR_CONDITIONS=()
for skip in "${SKIP_DIRS[@]}"; do
  FIND_SKIP_DIR_CONDITIONS+=(-not -path "*/${skip}/*")
done

# 直下のドットファイルを ~/ に symlink する
# ln コマンドのオプション
  # -s シンボリックリンクを作る
  # -n リンク先がディレクトリへのシンボリックリンクでも、その中に入らずリンク自体を扱う
  # -f 既存の target があれば削除して上書きする
  # -v 実行内容を表示する
for file in .??*; do
  [ -d "$file" ] && continue
  should_skip_file "$file" && continue
  link_path "${DOT_FILES_DIRECTORY}/${file}" "${HOME}/${file}"
done

# ディレクトリごと symlink を張る
for sym_path in "${SYMLINK_DIR_PATHS[@]}"; do
  parent_dir=$(dirname "$sym_path")
  mkdir -p "${HOME}/${parent_dir}"
  link_path "${DOT_FILES_DIRECTORY}/${sym_path}" "${HOME}/${sym_path}"
done

# 直下のドットディレクトリを再帰的にたどり、ディレクトリは作成し、ファイルと symlink は個別に symlink する。
# ディレクトリごと symlink すると ~/.claude のようにアプリが生成物を書き込む実体ディレクトリと衝突し、管理したくないファイルもg管理されてしまう。
# （dotfiles に実在するファイルだけが対象になるので、.codex のように一部だけ管理したいディレクトリでも置いたファイルしかリンクされない）
for dir in .??*/; do
  dir="${dir%/}"
  should_skip_dir "$dir" && continue

  # ディレクトリ構造を作成（SKIP_DIRS 配下は除外）
  find "$dir" -type d "${FIND_SKIP_DIR_CONDITIONS[@]}" -print0 |
    while IFS= read -r -d '' d; do
      should_skip_path "$d" && continue
      should_symlink_dir_path "$d" && continue
      mkdir -p "${HOME}/${d}"
    done

  # ファイルと symlink を symlink（SKIP_DIRS と SKIP_FILES の除外）
  find "$dir" \( -type f -o -type l \) "${FIND_SKIP_DIR_CONDITIONS[@]}" "${FIND_SKIP_FILE_CONDITIONS[@]}" -print0 |
    while IFS= read -r -d '' f; do
      should_skip_file "$f" && continue
      should_skip_path "$f" && continue
      should_symlink_dir_path "$f" && continue
      link_path "${DOT_FILES_DIRECTORY}/${f}" "${HOME}/${f}"
    done
done

# このリポジトリの Git フックを配布する。
# symlink や core.hooksPath だと、sandbox 内から書き換えられるファイルが sandbox 外のコミット時に実行されるため、コピーする。
mkdir -p .git/hooks
install -m 755 git-hooks/pre-commit .git/hooks/pre-commit
echo ".git/hooks/pre-commit"$'\t'"<- git-hooks/pre-commit"

echo "===================="
echo "complete!"
