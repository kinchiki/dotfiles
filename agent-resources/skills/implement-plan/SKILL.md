---
name: implement-plan
description: >-
  チケットに書かれた承認済みプランに従い、ブランチ作成、タスクの実装・テスト、必要な独立レビューを行う。
  プランの実装を依頼されたとき、または prepare-implementation から実装を引き継ぐときに使う。
---

# implement-plan

チケットの承認済みプランを端から端まで実行する: feature branch を作成し、T タスクをテスト込みで実装し、lint / test を緑にし、risk に応じた独立レビューを受け、チケットのチェックを更新して commit-changes と open-pr-followup へ引き継ぐ。
承認済みプランの拘束項目は contract である。contract から外れる必要がない限り re-plan しない。

## Resources

- `../prepare-implementation/references/implementation-plan.md`: Step 0 で「設計状態と再開」「子チケット」「拘束力」を読み、対象、承認状態、拘束項目を確認する。
- `../write-ticket/SKILL.md`: チケット本文の部分更新に使う。コメントは `../write-ticket/references/ticket-template.md` の「コメント」に従う。
- `../write-ticket/references/tracker-linear.md`: Linear のチケットを読み書きする前に読む。
- `../ai-review/SKILL.md`: lint / test が緑になり、実際の diff が medium または high risk に分類された後にコードレビューを委譲する直前に読む。low risk では読まない。
- `../ai-review/references/test-selection-policy.md`: Step 0 でテスト方針を抽出する直前に読む。
- `../ai-review/references/change-necessity-policy.md`: Step 4 で review finding の対応要否を判断する前に読む。

## Hard constraints

- planning / approval mode が有効な場合は、1〜2行の実行 outline だけを示して終了し、plan を再提示・再議論しない。
- default branch では作業しない。
- チケットのチェックボックスとコメントは orchestrator だけが更新する。チェックは Step 5 の節目でまとめて更新し、セッション中の進捗はエージェントのタスク一覧で追う。
- 次のいずれかが必要な場合は scope change として停止し、理由を説明する: 完了条件・対応方法・決めたこと・やらないことに反する / プランの拘束項目を変える / 「変更範囲」に無い面を変更する。ユーザーが方針の変更を決めた場合は、チケットの該当箇所を更新し、方針変更のコメントを残す。
- 拘束項目を変えない逸脱（「読み始める場所」に無い test・fixture・生成物・同じモジュール内の file の変更、command の修正など）は停止せずに進め、Report に書く。
- 発生可能性と影響に見合う事象だけを専用実装として実装する。低確率で単純なエラー処理で足りる事象は、専用実装の対象外とし、単純なエラー処理で対処する。
- test を弱める・削除する・skip / pending にしない。
- AI review の全 finding は severity にかかわらず評価とともにユーザーへ提示する。承認が必要な finding の範囲は Step 4 に従う。
- 承認が必要な finding は、ユーザーの承認前に修正、見送りの確定、PR body への記録を進めない。レビューに関する停止条件は Step 4 に従う。
- 同一実装に対する2回目以降の AI review が必要なときは、再レビューの理由と対象を提示してユーザーの明示的な確認を得る。
- orchestration には現在の AI agent で利用できる上位推論モデルを使う。満たせない、または確認できない場合は一度警告し、ユーザーが明示的にその trade-off を受け入れた場合だけ、弱い設定のまま続行する。
- lint / test の修正ループは最大 3 round。
- 次のいずれかに該当する場合は停止して報告する: チケットが欠落・曖昧で次の未チェック T タスクを特定できない / working tree に無関係な変更がある / 既存 branch や ticket の衝突を安全に解決できない / scope change が必要 / 3 round 経ても lint / test が失敗する / 明示的な同意後も必須の独立 reviewer が実行できない / Step 4 のレビューに関する停止条件に該当する。

## Workflow

### Step 0: Load the plan and prepare the branch

- 指定されたチケットの全文と repo convention file（`CLAUDE.md` / `AGENTS.md`）を読む。再開時は、必要なら最新のコメントを数件読む。
- 実装対象を決める。単一チケットでは、状態が `approved` でない場合は停止する。親チケットが指定された場合は、`approved` で未チェックの T タスクがあり、blocked_by がすべて完了している最初の子チケットを対象にし、該当が無い場合は停止する。
- 対象が子チケットの場合は親チケットも読み、共通の「設計」「変更範囲」と、子チケットが参照する完了条件を抽出に含める。
- 再開時は、チケットのチェックとコミット履歴を突き合わせ、ずれていればまとめて直す。
- `../ai-review/references/test-selection-policy.md` を読み、計画、実装、レビューで使うテスト選定基準として保持する。
- プラン全体は要約せず、実行に必要な状態だけを抽出する。
  - goal: 「対応内容」から 1 行
  - 完了条件（子チケットではその子チケットの完了条件）
  - 「決めたこと」「やらないこと」
  - 未チェックの T タスクと、「タスクの完了条件とテスト」の完了条件・依存・テスト
  - 「設計」「変更範囲」「まれなケース」
  - lint / test コマンド（チケットが repo convention file より優先）
- 「AIレビュー」は実装 contract として扱わない。
- working tree が clean であることを要求する。そうでなければ停止する。
- 対象のチケットのステータスを着手済みにする。
- clean な tree から feature branch を作る: `git switch -c <branch>`。ブランチ名は repo convention に従い、チケット ID を含める（Linear が PR を自動でひも付ける）。既存の ticket branch があれば再利用する。

### Step 1: Implement tasks in order

- 未チェックの T タスクを依存順に実装する。基本は sequential に進める。
- リスクが low・medium で、依存を満たした ready な task が複数あり、各 task に重ならない file set を実行時に割り当てられる場合に限り、worker へ並列に委譲する。それ以外は serialize する。委譲先はその環境で公開されているかで選ぶ:
  - `task-implementer` が公開されていればそれを使う（Claude では sub-agent、Codex では agent として公開されている場合）。
  - `task-implementer` が無い環境では、その環境の標準 worker（sub-agent 相当）を使う。
  - どちらの worker 機構も使えない環境: 委譲せず orchestrator が **逐次実行**する。
  - worker brief は承認済みプランの task を実コードに合わせて具体化したものにし、task の範囲を広げない。
  - worker brief には task 名、intent、期待する成果とタスクの完了条件、task が従う決定と設計、「変更範囲」の制約、実行時に割り当てた file set、追加・更新する test、`test-selection-policy.md`、local convention を含める。
  - worker は commit、branch 作成、チケットの更新を行わない。
  - 委譲の前後で `git status --short` と `git diff` を比較して worker が変更した file を特定し、割り当てた file set の外の変更がある場合は、その task を完了にせずに原因を確認する。
  - worker が file set の不足で `status: blocked` を返し、追加する file が拘束項目を変えない場合は、file set を広げて再委譲するか orchestrator が実装する。
  - それ以外の `status: blocked` または `needs-strong-implementer` の場合は、その task を完了にせず、serialize するかユーザーに確認する。

### Step 2: Run targeted checks and mark tasks done

- task が production code に触れる、挙動を変える、medium・high risk である、または後で失敗箇所の特定が難しくなる場合だけ、その task の後に targeted lint / test を実行する。docs / copy / type のみの task はまとめて実行してよい。
- task の完了条件とテストが通った場合だけ、エージェントのタスク一覧でその task を完了にする。

### Step 3: Run the full suite, trace the diff, and classify risk

- review や引き継ぎの前に、該当する full lint / test suite を実行する。失敗した場合は修正して再実行し、最大 3 round までとする。それでも失敗する場合は停止して出力を報告する。
- lint / test が緑になったら、`git status --short` の全変更 file をタスク ID に対応づける（diff trace）。どのタスクにも対応しない変更は戻すか、scope change として停止する。「変更範囲」に無い面を変更していないことも確認する。
- diff trace の後、実際の diff を分類する。
  - low: docs・comment・copy・軽微な type / test / UI 文言・style の変更 → self-review のみ。
  - medium: 通常の feature・bugfix・UI 挙動・API 隣接の変更 → 独立 review を 1 回。
  - high: auth・billing・permission・data 削除・migration・security・production data・広範な refactor・影響範囲不明 → 独立 review。P1 / P2 修正後にもう一度 review をするかユーザーに確認する。

### Step 4: Run independent review for medium/high risk

- medium・high risk の場合だけ `../ai-review/SKILL.md` を読み、未コミット差分を code review mode でレビューする。
- ai-review へ実装した AI、risk、目的、完了条件、lint / test 結果、特別なリスクを渡す。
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

### Step 5: Update the ticket

- commit の前に、完了した T タスクを1回の更新でまとめてチェックする。`👤 H` タスクは未チェックのまま残す。
- 中断・引き継ぎ時は、途中まで完了した T タスクをまとめてチェックする。
- 人がやる作業の結果を確かめた場合は、H タスクのチェックと、PR 外の操作のコメントを同じタイミングで行う。
- すべての T タスクが完了してチェック済みで、lint / test が緑で、Step 4 のレビューに関する停止条件に該当しない場合だけ完了とする。H タスクは完了の条件に含めない。

## Report

日本語で報告: 変更概要 / 主な変更ファイルと対応するタスク / 拘束項目を変えない逸脱 / lint・test 最終結果 / risk 分類と AI review 結果 / ユーザー承認に基づき対応した finding / 見送った finding / 未解決の必須修正 / 未完了の `👤 H` タスク。
その後 `commit-changes` で論理 commit を作る。commit 後、`open-pr-followup` で PR 作成と初回 follow-up を行う。
子チケットに分けた場合は、親チケットを渡して `prepare-implementation` を再開すると次の子チケットへ進むことを最後に伝える。
