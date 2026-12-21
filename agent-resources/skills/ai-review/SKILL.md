---
name: ai-review
description: >-
  コード差分、実装プラン、設計・技術判断を別系統の AI で読み取り専用レビューし、指摘や推奨と信頼性判定を返す。
  AI レビュー、独立レビュー、セカンドオピニオンの依頼時に使う。コードは未コミット差分を基本とし、明示指定時はコミット済み差分も扱う。
  コードに限り、実装で生じた未コミット差分が medium または high risk なら、lint・test の完了後、コミットや完了報告の前にコードレビューに使う。呼び出し元のワークフローでレビュー済みの場合は省略する
---

# ai-review

コード差分、実装プラン、設計・技術判断を別系統の AI でレビューし、結果を呼び出し元へ返す。

## Resources

- `references/reviewer-policy.md`: reviewer と risk の選択、wrapper の実行、信頼判定の扱いを決めるときに読む。
- `references/code-review.md`、`references/plan-review.md`、`references/advisory-review.md`: 選んだ mode のものだけを読む。
- `references/change-necessity-policy.md`: 結果を返す前に読み、各 finding の対応要否を判断する。
- `references/test-selection-policy.md`: plan review の review packet に本文を含めるときに読む。
- `references/reviewer-output-contract.md`: wrapper が reviewer の prompt に埋め込む。呼び出し元は読まない。

## Hard constraints

- 対象を編集しない。指摘の修正、plan への反映、lint / test、再レビューは呼び出し元へ任せる。
- 作成者と同じ系統の AI を独立 reviewer にしない。
- reviewer は wrapper 経由でだけ起動し、wrapper の信頼判定（`TRUSTED` / `UNTRUSTED` / `BLOCKED`）をそのまま使う。
- ユーザーの承認前に reviewer を再実行しない。

## Workflow

1. mode を選ぶ。呼び出し元が mode を指定した場合はそれを使う。対象が曖昧な場合は確認する。
   - code review: コード差分。引数なしは未コミット差分だけを対象にし、コミット済み差分はユーザーが明示した場合だけ含める。
   - plan review: チケットに書いた実装プラン（方針段階・詳細段階）。
   - advisory review: 設計・技術方針・アーキテクチャの判断、選択肢の比較、その他の実装以外の判断。
2. `references/reviewer-policy.md` に従って reviewer と risk を決める。作成者を特定できない場合は確認する。
3. 選んだ mode の reference に従って入力を用意し、`references/reviewer-policy.md` に従って wrapper の結果を取得する。
   Codex から Claude Code への依頼では、ユーザーに手動起動コマンドを提示した直後に待機スクリプトを実行し、同じターンで結果を回収する。
   チケットがレビューの根拠なら、入力を用意する側が本文と判断に関わるコメントを読み、該当箇所を出典の URL とともに reviewer へ渡す。
   子チケットが親の完了条件や決定を参照する場合は、その箇所も含める。
   呼び出し元が取得済みの最新の内容は再利用し、足りない箇所を利用可能な connector や CLI で取得する。
   必要な資料を取得できない場合は、レビューで判断できない点を明示する。
4. `references/change-necessity-policy.md` で各 finding を必須修正・任意改善・対応不要に評価し、元の severity と finding に対象の実コードや資料に照らした評価と根拠を添える。

## Output

日本語で次を返す。

- mode、対象、risk
- reviewer、model、effort（wrapper の出力にない場合は、risk に対応する値を `scripts/review-models.sh` で確認する）
- 信頼判定。`TRUSTED` 以外では、原因とレビュー結果も示す
- finding と評価、または `No findings`。advisory review では `references/advisory-review.md` の `## Result` の項目
- 呼び出し元が次に判断すべき対応
