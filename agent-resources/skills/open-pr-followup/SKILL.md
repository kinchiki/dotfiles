---
name: open-pr-followup
description: >-
  open-pr で PR を作成し、GitHub Actions CI と AI レビューの初回結果を待って、失敗や指摘への対応を専門スキルへ委譲する。
  PR 作成後の CI・レビュー対応まで依頼されたとき、または implement-plan / commit-changes 完了後に使う。
---

# open-pr-followup

PR を作成し、初回の CI と AI レビューを確認して、必要な follow-up を専門スキルに委譲する orchestrator 。

## Scope

- `open-pr` で PR を作る。
- CI と AI review / unresolved review comments を確認する。
- CI failure は `references/followup-workflow-details.md` の「Inspect Checks」に従って調査・修正する。
- review comments は `address-pr-comments` に委譲する。
- 必要なら push の前に `update-pr-description` で PR description の整合性を取り直す。
- 残った未コミット差分は、ユーザー確認後に `commit-changes` で commit し、push する。

## Resources

- `references/followup-workflow-details.md`: PR metadata、poll fallback、CI inspection、lane integration、push command が必要なとき読む。
- `scripts/poll-pr-signals.sh`: wait / poll / CI / AI review / unresolved thread の集約に使う。
- `../ai-review/references/test-selection-policy.md`: Step 3 で外部の follow-up lane へ委譲する直前に読む。
- `../ai-review/references/change-necessity-policy.md`: Step 3 で review 対応を委譲する直前に読む。
- `../create-verification/SKILL.md`: レビュー / CI 対応後の verification を追記する直前に読む。
- `../run-verification/SKILL.md`: レビュー / CI 対応後の verification を実行する直前に読む。

## Hard constraints

- PR 作成だけなら `open-pr` で止める。
- dirty tree は `commit-changes` に引き渡す。
- follow-up 修正 (review 指摘・CI 失敗) は commit せずに差分を提示し、commit、PR description 更新、push、reply、resolve の承認を1回の確認でまとめて取る。
- review 指摘や CI failure を直した後に手動 verification が必要なら、run / skip も同じ確認で決め、run の場合は commit 前に実行する。
- PR description は push の前に更新する。push で起動する AI review が古い本文を読むのを防ぐため。
- push と GitHub writeback は確認ポイントを守る。
- concrete PR が必要。
- test を弱める・削除・skip する行為は禁止。
- follow-up cycle は最大 2 回。
- コマンド出力は全文を貼らず、要点だけを報告する。

## Workflow

### Step 0: Prerequisites

ユーザーが post-PR follow-up を求めているか確認する。
working tree が clean か `open-pr` に渡せるなら進める。
dirty tree は `commit-changes` に引き渡し、initial PR 作成は `open-pr` に委譲する。

### Step 1: Create PR and get identity

`open-pr` を実行する。
`references/followup-workflow-details.md` に従い、作成した PR の URL、番号、head と base を確定する。

### Step 2: Wait and poll

同資料の「Wait And Poll」「Inspect Checks」に従い、CI、AI review、未解決スレッドを確認する。
AI review が検出できなくても CI inspection は続ける。

### Step 3: Delegate follow-up work

CI failure は同資料の「Inspect Checks」に従って対応する。
Actionable review comments がある場合は `address-pr-comments` に委譲する。
CI の修正もある場合は先に終え、未コミットのまま委譲先の確認に含める。
委譲先には、commit、push、GitHub writeback の前にユーザー確認を取り、`../ai-review/references/test-selection-policy.md` を適用するよう指示する。
review 対応の委譲先には、`../ai-review/references/change-necessity-policy.md` の本文を渡し、指摘への対応要否の判断に適用するよう指示する。
挙動が変わる修正では、委譲先の確認の前に `create-verification` で既存 verification へ必要な確認を追記し、`run-verification` を実行するかスキップするかも同じ確認で聞くよう指示する。
委譲先が承認された操作を完了するまで待つ。
PR description 更新が承認されなかった場合は、別途実行せず残件として報告する。

### Step 4: Commit and push remaining changes

委譲先が扱わなかった未コミット差分がある場合だけ、次の順に進める。

1. 挙動が変わる修正なら、`create-verification` で既存 verification へ必要な確認を追記する。
2. 差分を提示し、verification の run / skip と、commit、PR description 更新、push の承認を1回の確認でまとめて取る。
3. run が選ばれた場合は `run-verification` を実行する。問題が見つかって修正した場合は 2 からやり直す。
4. 承認された範囲で、`commit-changes` による local commit、`update-pr-description`、`references/followup-workflow-details.md` の「Push Remaining Fixes」の順に実行する。

verification のスキップが選ばれた場合は、理由を報告へ残す。
次 cycle のため Step 2 で再度待つ。

### Step 5: Report

日本語で報告：
- PR URL
- CI status と failing / external checks
- AI review / unresolved comment status
- 委譲した専門スキル と実施内容
- 最終 lint / test status
- push / writeback 完了状況
- 残件と最終 status (`完了`、`追加対応待ち`、`ブロック中`)
