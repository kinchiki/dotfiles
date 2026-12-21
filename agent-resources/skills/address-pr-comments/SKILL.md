---
name: address-pr-comments
description: >-
  GitHub PR のレビュー指摘（bot を含む）を実コードに照らして分類し、承認された修正・commit・push・返信・解決を行う。
  未解決レビューコメントやレビュー本文への対応を依頼されたときに使う。
---

# address-pr-comments

GitHub PR のレビュー指摘を、実コードに照らして直すスキル。
コメント本文だけで判断せず、対象行と周辺コードを読んでから対応可否を決める。

## Scope

- 未解決の inline review thread と review summary body を扱う。
- `coderabbitai`、`copilot` などの bot コメントも扱う。
- 通常の PR conversation コメントは対象外にする。
- 通常コメントに実質的な指摘がある場合は、範囲を広げるかユーザーに確認する。
- ユーザー承認済み review 対応の実装、quality gate、実装後の作業範囲確認、承認された local commit、`update-pr-description` による PR description 更新、push、対象 thread への reply、thread resolve を扱う。
- Review summary body は実装対象に含めるが、inline thread ではないため reply / resolve の対象外にする。

## Resources

- `references/github-review-thread-commands.md`: Step 1 の fetch command と field contract、Step 9 の reply / resolve command と writeback 条件が必要になったら読む。
- `../ai-review/references/change-necessity-policy.md`: Step 2 の各指摘を判定する前に読む。
- `../ai-review/references/test-selection-policy.md`: Step 2 でテスト追加を求める review 指摘を判定する直前に読む。
- `../update-pr-description/SKILL.md`: Step 8 で PR description 更新を委譲するときに読む。

## Hard constraints

- Orchestrator は現在の AI agent で利用できる上位推論モデルを使う。満たせない、または確認できない場合は一度警告し、ユーザーが明示的にその trade-off を受け入れた場合だけ、その設定のまま続行する。
- すべての判定で、対象コードの `file:line` を確認して引用する。
- dirty tree で別ブランチに切り替える必要がある場合は、stash や破棄をせずに確認する。
- test を弱める、削除する、skip / pending にする行為は禁止する。
- 3 回修正しても lint / test が通らない場合は停止して失敗内容を報告する。
- すべての review finding はユーザーへ提示する。`must-fix` と `recommend-fix` は、項目ごとの修正または見送りの明示承認を得てから実装する。
- quality gate 完了後に commit、PR description 更新、push、reply、resolve のどこまでを実行するかユーザーへ確認し、承認された操作までのみを実行する。
- PR description は、実装後の作業範囲としてユーザーが承認した場合に `update-pr-description` で状態に合わせて確認または更新し、実装と矛盾しない既存内容は保持する。
- inline thread の reply と resolve は個別に承認範囲を確認し、対象 finding の対応方針と writeback 条件を満たす操作だけを実行する。
- コマンド出力は全文を貼らず、判定根拠、失敗要点、commit URL、thread status だけを報告する。

## Workflow

### Step 0: Resolve the PR

- PR 番号、`owner/repo#123`、PR URL の順に優先して対象 PR を決める。
- 指定がなければ current branch の PR を使う。
- `owner`、`repo`、PR number を確定する。
- `git status --porcelain` を確認する。
- Codex では GitHub コネクタを使い、PR 未指定時は `search_prs` の `head:<branch>` で候補を絞る。
  `get_pr_info` で head のリポジトリ、ブランチ、SHA を確認し、対象が一意に決まらなければ PR 番号を確認する。
- Codex では対象ブランチと `git rev-parse HEAD` が PR の head と一致することを確認する。
  別ブランチなら clean tree のときだけローカルで切り替える。
  取得や同期が必要なら通常ターミナルでの fetch・checkout をユーザーに依頼し、一致を確認してから進む。
- Claude Code では以下で PR を特定し、別ブランチなら clean tree のときだけ `gh pr checkout <n>` を実行する。

```bash
gh repo view --json nameWithOwner -q .nameWithOwner
gh pr view <n-or-omit> --json number,headRefName,baseRefName,url,state,title
```

### Step 1: Fetch unresolved feedback

`references/github-review-thread-commands.md` を読み、unresolved inline thread と review summary body を取得する。

- 1 つの unresolved thread を 1 つの論理コメントとして扱う。
- inline thread は GraphQL `id` と comment metadata を保持し、reply / resolve の対象 thread として後続 step に渡す。
- `isOutdated` は triage の材料として残す。
- unresolved feedback が 0 件なら報告して停止する。

### Step 2: Triage each item

- 各コメントの `path` と `line` 周辺、`diffHunk`、関連する現行コードを読む。
- `isOutdated` が true か、現行コードがコメント内容と一致しない場合は skip 寄りに判断し、理由を書く。
- テスト追加を求める指摘を判定する前に `../ai-review/references/test-selection-policy.md` を読む。
- 同方針が除外する直接保証チェックだけを求める指摘は `recommend-skip` に分類し、方針を理由として記録する。
- `../ai-review/references/change-necessity-policy.md` を読み、各指摘を共通基準で評価し、根拠を `approach_or_reason` に記録する。
- reviewer や bot の severity は元の評価として保持し、対応要否と bucket は共通基準で判断する。
- 各項目を必ず 1 つの bucket に分類する。

| Bucket | Meaning |
|--------|---------|
| `must-fix` | 共通基準で「必須修正」と評価した問題。 |
| `recommend-fix` | 共通基準で「任意改善」と評価した提案。 |
| `recommend-skip` | 共通基準で「対応不要」と評価した指摘。outdated、誤指摘、要件との衝突、対応済みの指摘も含む。 |

各判定は次の形にする。

```text
{ id, source, author, summary, verdict, approach_or_reason, files_to_touch }
```

### Step 3: Present and confirm

- `must-fix`、`recommend-fix`、`recommend-skip` の表をユーザーに出し、`must-fix` と `recommend-fix` の各項目について修正または見送りの明示承認を得る。
- `recommend-skip` は理由とともに表に含めて採否を聞かず、見送りとして扱う。ユーザーが異論を示した項目は `recommend-fix` として扱う。
- 見送った項目は理由とともに記録する。
- 確認用の質問ツールがある場合は使い、ない場合は番号付きの短い質問で確認する。

### Step 4: Implement approved work

- ユーザーが修正を承認した項目だけを実装する。
- 見送った項目は理由とともに報告へ記録する。
- 同じ不具合への指摘は一つの修正にまとめ、回帰テストも同じ担当者が扱う。
- 個別に実装・検証でき、`files_to_touch` が重ならない修正だけ、標準エージェントに並列で任せてよい。
- 委譲時は承認済みの指摘と担当ファイルを示し、指摘から読み取れない制約があれば補う。
- 担当者は担当外の編集が必要になったら編集前に親へ返し、コミット・ブランチ作成・push は親に任せる。
- 親は全担当者の完了を待ち、検証結果と最終差分を承認済みの指摘に照らして確認する。

### Step 5: Run quality gate

- 対象 repo の lint / test コマンドを `CLAUDE.md` や既存設定から特定する。
- 失敗した場合は code を直して再実行する。
- 修正と再実行は最大 3 round にする。
- 最後に関連する full suite を 1 回通す。

### Step 6: Confirm post-implementation actions

- quality gate の完了後、外部状態を書き換える前に、変更ファイル、テスト結果、作成予定の commit、対象 thread を要約して提示する。
- 次の各操作をどこまで実行するかユーザーへ確認する: `commit`、PR description 更新、`push`、reply、resolve。
- file change がない操作は `not applicable` として報告し、確認対象から除外する。

### Step 7: Commit

- Step 6 で `commit` が承認された場合、file change がある場合は `commit-changes` を使って local commit を作る。
- comment と commit の対応関係を記録する。
- 1 つの commit が複数コメントを直した場合は、各コメントに同じ commit URL を使う。
- 1 つのコメントに複数 commit が必要な場合は、そのコメントの修正を最も直接含む commit URL を使う。

### Step 8: Update PR description

- Step 6 で PR description 更新が承認された場合、`update-pr-description` を実行し、対象 PR の description/body が実装後の状態と矛盾しないことを確認する。
- 本文更新が不要なら、変更なしの確認結果を受け取ってそのまま進める。
- 本文更新が必要なら、reply / resolve の前に完了させる。
- PR description 更新が承認されなかった場合は、本文を変更せず、その旨を report に記録する。

### Step 9: Push

- Step 6 で `push` が承認された場合だけ、PR description 更新の実行または変更不要の確認後に current PR branch に push する。
- Codex で push が承認された場合は、承認した変更の commit 後に `git rev-parse HEAD` を記録し、対象の head リポジトリとブランチを示して通常ターミナルでの push をユーザーに依頼する。
  push 済みなら再実行は不要とする。
  `get_pr_info` で同じ PR の head リポジトリ、ブランチ、`head_sha` を再取得する。
  push 対象と一致しない場合や確認できない場合は、返信・解決に進まず停止する。
- Claude Code で push が承認された場合は以下を実行し、push 後に commit が PR 上で参照できることを確認する。

```bash
git push
```

Commit URL は PR URL に対する commit URL にする。

```text
<pr-url>/commits/<commit-sha>
```

### Step 10: Reply and resolve review threads

- Step 6 で reply が承認された実装済みまたは見送りの inline review thread ごとに reply する。
- Step 6 で resolve が承認された inline review thread を、reply 成功後に resolve する。
- reply / resolve の command、body format、実行順序、writeback 条件は `references/github-review-thread-commands.md` に従う。
- Review summary body 由来の項目は、reply / resolve 対象なしとして report に含める。

### Step 11: Report

日本語で次を報告する。

- コメントごとの source / author、verdict、実施内容または見送り理由、変更ファイル。
- lint / test の最終状態。
- Step 6 で確認した commit、PR description 更新、push、reply、resolve の実行範囲。
- 作成した commit hash と push 結果。
- PR description 更新結果。
- reply / resolve した inline thread。
- reply / resolve 対象外にした review summary body または skipped thread。
- 残件がある場合は、理由と次の action。
