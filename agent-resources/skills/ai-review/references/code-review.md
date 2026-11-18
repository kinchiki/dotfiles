# Code Review

- 引数なしでは、wrapper が未コミット差分（staged・unstaged・未追跡ファイル）をレビューする。
- コミット済み差分を含める場合だけ `--base <ref>` を渡す。wrapper は ref を SHA に解決し、そこから作業ツリーまでの合算差分と未追跡ファイルをレビューする。比較元が不明なら確認する。
- 分岐点と比較する場合は、先に別コマンド `git merge-base origin/main HEAD` で SHA を取得し、その SHA をリテラルで `--base` に渡す。
- 未コミット差分が空でも、コミット済み差分へ自動で切り替えない。差分が空なら wrapper は exit 3 で停止し、不正な引数や ref では exit 2 で停止する。
- 任意の終点を持つ commit range や PR はレビュー対象にしない。
- wrapper の prompt は固定のため、呼び出し元から渡された目的・受入基準・lint / test 結果・特別なリスクは reviewer へ渡さず、finding の評価に使う。
