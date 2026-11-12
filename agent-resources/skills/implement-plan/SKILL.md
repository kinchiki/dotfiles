---
name: implement-plan
description: >-
  承認済みの実装プランファイル（plan.md）を契約とし、同一セッションの継続または新しいセッションで端から端まで実行する。
  feature branch を作成し、プランの `## タスク` をテスト込みで進め、lint / test を緑にする。
  リスクに応じて ai-review で独立レビューを受け、commit-changes で論理コミットを作り、open-pr-followup で PR 作成後の CI と AI レビュー初回フォローまで進める。
  承認済みプランを渡されて実装を始めるときに使う。
  例: 「implement-plan スキルで実装して」「プランを実装して」
  prepare-implementation がプランファイルを指す実装セッションを起動したときにも使う。
  これは prepare-implementation → implement-plan → commit-changes → open-pr-followup パイプラインの実装フェーズである。
---

# implement-plan

承認済みプランを端から端まで実行する: feature branch を作成し、`## タスク` をテスト込みで実装し、lint / test を緑にし、risk に応じた独立レビューを受け、commit-changes と open-pr-followup へ引き継ぐ。
承認済みプランの拘束項目は contract である。contract から外れる必要がない限り re-plan しない。

## Resources

- `../prepare-implementation/references/plan-template.md`: Step 0 で plan file を読む直前に `## 状態` と `## 拘束力` を読み、承認状態の確認と、拘束項目と非拘束項目の区別に使う。
- `../ai-review/SKILL.md`: lint / test が緑になり、実際の diff が medium または high risk に分類された後にコードレビューを委譲する直前に読む。low risk では読まない。
- `../ai-review/references/test-selection-policy.md`: Step 0 でテスト方針を抽出する直前に読む。
- `../ai-review/references/change-necessity-policy.md`: Step 4 で review finding の対応要否を判断する前に読む。

## Hard constraints

- planning / approval mode が有効な場合は、1〜2行の実行 outline だけを示して終了し、plan を再提示・再議論しない。
- default branch では作業しない。
- `## タスク` のチェックボックスと `## 実行メモ` は orchestrator だけが編集し、チェックボックスを進捗の唯一の source として使う。
- 次のいずれかが必要な場合は scope change として停止し、理由を説明する: ゴール・受入基準・決定事項・やらないことに反する / plan の拘束項目を変える / `## 変更面` に無い面を変更する。決定事項に反する必要がある場合は、変更が必要な決定事項の ID と理由を報告する。
- 拘束項目を変えない逸脱（`## 影響範囲と既存パターン` に無い test・fixture・生成物・同じモジュール内の file の変更、command の修正など）は停止せずに進める。後続 task、再開したセッション、reviewer が知るべき逸脱は `## 実行メモ` に1行で記録する。
- 発生可能性と影響に見合う事象だけを専用実装として実装する。低確率で単純なエラー処理で足りる事象は、専用実装の対象外とし、単純なエラー処理で対処する。
- test を弱める・削除する・skip / pending にしない。
- AI review の全 finding は severity にかかわらず評価とともにユーザーへ提示する。承認が必要な finding の範囲は Step 4 に従う。
- 承認が必要な finding は、ユーザーの承認前に修正、見送りの確定、PR body への記録を進めない。レビューに関する停止条件は Step 4 に従う。
- 同一実装に対する2回目以降の AI review が必要なときは、再レビューの理由と対象を提示してユーザーの明示的な確認を得る。
- orchestration には現在の AI agent で利用できる上位推論モデルを使う。満たせない、または確認できない場合は一度警告し、ユーザーが明示的にその trade-off を受け入れた場合だけ、弱い設定のまま続行する。
- lint / test の修正ループは最大 3 round。
- 次のいずれかに該当する場合は停止して報告する: plan が欠落・曖昧で次の未チェック task を特定できない / working tree に無関係な変更がある / 既存 branch や ticket の衝突を安全に解決できない / scope change が必要 / 3 round 経ても lint / test が失敗する / 明示的な同意後も必須の独立 reviewer が実行できない / Step 4 のレビューに関する停止条件に該当する。

## Workflow

### Step 0: Load the plan and prepare the branch

- 指定された絶対パスの plan file と repo convention file（`CLAUDE.md` / `AGENTS.md`）を読む。
- 実装対象を決める。single では plan の `Status` が `approved` でない場合は停止する。sliced では、`approved` で未チェックのタスクがあり、blocked_by がすべて完了している最初のスライスを対象にし、該当が無い場合は停止する。
- `../ai-review/references/test-selection-policy.md` を読み、計画、実装、レビューで使うテスト選定基準として保持する。
- plan 全体は要約せず、実行に必要な状態だけを抽出する。
  - goal: `## 要件` から 1 行
  - acceptance criteria: AC ID（sliced の場合は対象スライスの delivers だけ）
  - decisions: 未チェック task の `implements` が参照する decision の ID と内容
  - 未チェック task（sliced の場合は対象スライスのタスクだけ）: id、implements、depends_on、done_when、test
  - `## 変更面`、`## 展開順`、`## まれなケースの扱い`、`## 実行メモ`
  - lint / test コマンド（plan が repo convention file より優先）
- `## AIレビュー` は実装 contract として扱わない。
- 今回の plan ID のディレクトリ（`.ai-local/plans/<plan-id>/`）を除き、working tree が clean であることを要求する。そうでなければ停止する。
- clean な tree から feature branch を作る: `git switch -c <type>/<plan-id>-<slug>`。sliced の場合は `<slug>` の末尾に `-s<N>` を付ける。`<type>` は repo convention に従い、既存の ticket branch があれば再利用する。

### Step 1: Implement tasks in order

- 未チェック task を依存順に実装する。基本は sequential に進める。
- plan の `Risk` が low・medium で、depends_on を満たした ready な task が複数あり、各 task に重ならない file set を実行時に割り当てられる場合に限り、worker へ並列に委譲する。それ以外は serialize する。委譲先はその環境で公開されているかで選ぶ:
  - `task-implementer` が公開されていればそれを使う（Claude では sub-agent、Codex では agent として公開されている場合）。
  - `task-implementer` が無い環境では、その環境の標準 worker（sub-agent 相当）を使う。
  - どちらの worker 機構も使えない環境: 委譲せず orchestrator が **逐次実行**する。
  - worker brief は承認済み plan の task を実コードに合わせて具体化したものにし、task の範囲を広げない。
  - worker brief には task 名、intent、期待する成果と `done_when`、task が従う decision、`## 変更面` の制約、実行時に割り当てた file set、追加・更新する test、`test-selection-policy.md`、local convention を含める。
  - worker は commit、branch 作成、plan file の編集を行わない。
  - 委譲の前後で `git status --short` と `git diff` を比較して worker が変更した file を特定し、割り当てた file set の外の変更がある場合は、その task をチェックせずに原因を確認する。
  - worker が file set の不足で `status: blocked` を返し、追加する file が拘束項目を変えない場合は、file set を広げて再委譲するか orchestrator が実装する。
  - それ以外の `status: blocked` または `needs-strong-implementer` の場合は、その task をチェックせず、serialize するかユーザーに確認する。

### Step 2: Run targeted checks and mark tasks done

- task が production code に触れる、挙動を変える、medium・high risk である、または後で失敗箇所の特定が難しくなる場合だけ、その task の後に targeted lint / test を実行する。docs / copy / type のみの task はまとめて実行してよい。
- task の `test` と `done_when` が通った場合だけ `- [x]` にする。

### Step 3: Run the full suite, trace the diff, and classify risk

- review や引き継ぎの前に、該当する full lint / test suite を実行する。失敗した場合は修正して再実行し、最大 3 round までとする。それでも失敗する場合は停止して出力を報告する。
- lint / test が緑になったら、今回の plan ID のディレクトリを除く `git status --short` の全変更 file をタスク ID に対応づける（diff trace）。どのタスクにも対応しない変更は戻すか、scope change として停止する。`## 変更面` に無い面を変更していないことも確認する。
- diff trace の後、実際の diff を分類する。
  - low: docs・comment・copy・軽微な type / test / UI 文言・style の変更 → self-review のみ。
  - medium: 通常の feature・bugfix・UI 挙動・API 隣接の変更 → 独立 review を 1 回。
  - high: auth・billing・permission・data 削除・migration・security・production data・広範な refactor・影響範囲不明 → 独立 review。P1 / P2 修正後にもう一度 review をするかユーザーに確認する。

### Step 4: Run independent review for medium/high risk

- medium・high risk の場合だけ `../ai-review/SKILL.md` を読み、未コミット差分を code review mode でレビューする。
- ai-review へ実装した AI、risk、目的、受入基準、lint / test 結果、特別なリスクを渡す。
- ai-review は差分を編集せず、reviewer、信頼性判定、finding を返す。
- orchestrator が `../ai-review/references/change-necessity-policy.md` と実コードに照らして全 finding を評価し、必須修正・任意改善・対応不要を判定する。
- 元の severity と finding を保持し、全 finding を対象、根拠、共通基準による評価、対応推奨とともにユーザーへ提示する。
- 必須修正・任意改善と評価した finding と、reviewer が P1 とした finding は、各 finding について修正または見送りの明示承認を得る。
- 対応不要と評価した P2・P3 の finding は採否を聞かず、見送りとして扱う。ユーザーが異論を示した finding は、承認が必要な finding として扱う。
- ユーザーが修正を承認した finding だけを実装し、lint / test を再実行する。
- 見送った finding は評価と理由を報告へ記録する。
- レビューに関する停止条件は次のいずれかとし、該当する間は commit と PR 作成へ進まない: 承認が必要な finding の採否判断が未完了 / 修正を承認した finding の対応・検証が未完了 / 必須修正と判定した問題が未解決。必須修正の問題は見送りが承認されても停止理由に残す。
- 修正後に再レビューが必要な場合は、再レビューの理由、前回からの変更点、レビュー対象をユーザーへ提示して明示的な確認を得てから AI review を再実行する。確認が得られない場合は再レビューを実行せず停止する。
- 修正後に必要な再レビューで新しい finding が返った場合も、同じ承認フローを繰り返す。
- すべての `## タスク` がチェック済みで、lint / test が緑で、この Step のレビューに関する停止条件に該当しない場合だけ完了とする。

## Report

日本語で報告: 変更概要 / 主な変更ファイルと対応するタスク / `## 実行メモ` に記録した逸脱 / lint・test 最終結果 / risk 分類と AI review 結果 / ユーザー承認に基づき対応した finding / 見送った finding / 未解決の必須修正。
その後 `commit-changes` で論理 commit を作る。commit 後、`open-pr-followup` で PR 作成と初回 follow-up を行う。
sliced の場合は、plan.md の path を渡して `prepare-implementation` を再開すると次のスライスへ進むことを最後に伝える。
