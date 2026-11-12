---
name: ai-review
description: >-
  未コミットまたは明示指定されたコミット済みのコード差分、または設計とタスクをまとめた実装プランを、作成した AI とは別系統の AI で読み取り専用レビューする。
  risk に応じた reviewer model を選び、Claude Code への送信同意、Codex sandbox、review packet、TRUSTED / UNTRUSTED / BLOCKED の判定を扱う。
  単独で「AIレビューして」「未コミット差分を別AIでレビュー」「このプランをAIレビュー」「設計をAIレビュー」と依頼されたとき、または implement-plan / prepare-implementation から独立レビューを委譲されたときに使う。
---

# ai-review

コード差分、または実装プランを別系統の AI でレビューし、指摘と信頼性判定を返す。
このスキルは対象を編集せず、指摘への対応を呼び出し元へ返す。

## Resources

- `references/reviewer-policy.md`: reviewer、risk、model、同意、共通の結果形式を決める前に読む。
- `references/reviewer-output-contract.md`: reviewer に要求する共通の最終メッセージ形式を確認するときに読む。
- `references/change-necessity-policy.md`: レビュー生成前と結果を返す前に読み、指摘の必要性と対応推奨を判断する。
- `references/code-review.md`: コード差分をレビューするときだけ読む。
- `references/plan-review.md`: 実装プランをレビューするときだけ読む。
- `references/test-selection-policy.md`: コードレビューの prompt またはプランレビューの review packet へテスト方針を含めるときに読む。

## Hard constraints

- review 中は production code、skill、plan file を編集しない。
- 指摘の修正、plan への反映、lint / test、再レビューは呼び出し元へ任せる。
- 信頼判定と再実行の扱いは `references/reviewer-policy.md` に従い、ユーザーの承認前に reviewer を再実行しない。
- 作成者と同じ系統の AI を独立 reviewer として扱わない。
- Claude Code への送信同意は、このスキルの起動をもって得られたものとして扱い、追加の確認を求めない。
- reviewer がローカル対象を調査できたと検証できる結果だけを信頼する。
- reviewer が `UNTRUSTED` または `BLOCKED` を自己申告した結果は、finding や行番号付き引用があっても `TRUSTED` として返さない。
- 必要な reviewer を実行できない場合は `BLOCKED` として停止する。

## Workflow

### Step 1: Select the review mode

- コード差分を対象にする場合は code review を選ぶ。
- 引数なしでは未コミット差分だけを扱う。コミット済み差分はユーザーが明示的に依頼した場合だけ `--base <ref>` で含める。比較元が不明なら確認する。未コミット差分が空でもコミット済みへ自動で切り替えない。
- 実装プラン（plan.md）を対象にする場合は plan review を選ぶ。設計だけのレビューを依頼された場合も、plan review で設計の観点を中心にレビューする。
- 対象が曖昧な場合は、どれをレビューするか確認する。
- code review では `references/plan-review.md` を読まない。
- plan review では `references/code-review.md` を読まない。

### Step 2: Select the reviewer

`references/reviewer-policy.md` を読み、作成者の AI 系統と実際の対象から risk と reviewer を決める。
model と effort は wrapper が `--risk` から決めるため、このスキルでは決めない。
作成者を会話、plan の metadata、または呼び出し元から特定できない場合は確認する。

### Step 3: Run the selected review

- `references/change-necessity-policy.md` を読み、レビュー生成に共通基準を適用する。
- code review では `references/code-review.md` に従う。
- plan review では `references/plan-review.md` に従う。
- 選択した mode の reference と `references/reviewer-output-contract.md` を追加で読む。code review と plan review では `references/test-selection-policy.md` も読む。

### Step 4: Return the result

`references/change-necessity-policy.md` を適用し、各 finding の評価（必須修正・任意改善・対応不要）と対応推奨を決める。
元の severity と finding を保持し、評価とその根拠を添える。

日本語で次を返す。

- mode と対象
- risk 分類
- reviewer、model、effort（wrapper の出力に含まれない場合は、risk に対応する値を `scripts/review-models.sh` で確認する）
- `TRUSTED` / `UNTRUSTED` / `BLOCKED`
- `[P1]` / `[P2]` / `[P3]` の指摘、または `No findings`
- 呼び出し元が次に判断すべき対応
- 信頼判定に失敗した場合は、`references/reviewer-policy.md` に従ってレビュー結果と原因を示す。
