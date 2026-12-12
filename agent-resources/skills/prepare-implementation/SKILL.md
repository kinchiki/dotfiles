---
name: prepare-implementation
description: >-
  GitHub・Linear のチケットや変更依頼から、設計とタスクをまとめた実装プランをチケットに書き、承認後に implement-plan へ渡す。
  実装前の設計・計画、既存プランの再開、次の子チケットの準備を依頼されたときに使う。
---

# prepare-implementation

チケットまたは依頼から承認済みのプランをチケットに書き、implement-plan へ渡す。
プランとタスクの正本はチケットとし、起票・本文の更新には `../write-ticket/SKILL.md` を使う。

```text
入力の解決 → 調査と質問 → 人間向け部分を書く → 方針レビュー
  → [G1] 方針の指摘の採否 ＋ 方針の合意
  → 実装者向け詳細を書く → 詳細レビュー（high risk でユーザーが選んだ場合だけ）
  → [G2] 指摘の採否 ＋ 最終承認 ＋ 実装開始か引き継ぎか
```

## 参照先

- `references/source-resolution.md`: Step 1 で入力種別を判定して内容を取得する前に読む。
- `references/decisions.md`: Step 2 の調査と質問を始める前に読む。G1 や G2 で新しいユーザー判断が生じたときにも従う。
- `references/implementation-plan.md`: 設計状態と再開、子チケット、タスク分解、承認後の拘束項目を確認するときに読む。
- `../write-ticket/references/tracker-linear.md`: Linear のチケットを読み書きする前に読む。
- `references/gates.md`: Step 4 の self-check を始める前に読み、G2 まで従う。
- `../implement-plan/SKILL.md`: Step 7 で同一セッションの実装開始が承認された後、実装へ進む直前に読む。

## 必須制約

- 準備中は production code を編集しない。書き込むのは対象のチケットと子チケット、AI レビューに渡す `.ai-local/` のスナップショットだけにする。
- ユーザーに聞くのは `references/decisions.md` の「ユーザーに聞く判断」だけにする。repo、チケット、ドキュメントで分かる事実を聞かない。
- 承認は G2 の最終承認だけで行う。G1 では方針の合意だけを扱い、承認も実装開始も扱わない。
- AI レビューの指摘の採否は `references/gates.md` の「指摘の採否」に従う。1件ずつ聞く指摘の一括承認を受け付けない。
- 最終承認の前に状態を `approved` にしない。

## Workflow

### Step 0: 再開位置を決める

既存のチケットは `references/implementation-plan.md` の「設計状態と再開」に従い、対象と再開する Step を決める。
入力が `.ai-local/plans/` の plan.md の場合は、進行中のものだけを対象にし、内容をチケットの構成に移してから同じく再開する。
それ以外は Step 1 から始める。

### Step 1: 入力を解決する

`references/source-resolution.md` に従って入力の全内容を取得または抽出する。
調査を始められない gap だけをこの時点で確認する。

### Step 2: 調査して、ユーザー判断を質問する

`references/decisions.md` に従ってコードベースを read-only で調査し、ユーザーに聞く判断と AI が決める判断に分ける。
ユーザー判断が残る間は質問ラウンドを回す。

### Step 3: 人間向け部分を書く

調査で分かった背景・目的、対応内容、完了条件、対応方法と、該当する決定・影響・やらないことを本文に反映し、設計状態を `方針レビュー待ち` にする。

### Step 4: 方針レビューと G1

`references/gates.md` に従って self-check と方針レビューを行い、G1 で指摘の採否と方針の合意を得る。
修正のフィードバックは人間向け部分に反映し、新しいユーザー判断が生じた場合は Step 2 の質問ラウンドで決めてから G1 をやり直す。
G1 で合意を得たら設計状態を `方針合意済み` にする。

### Step 5: 実装者向け詳細を書く

`references/implementation-plan.md` の「子チケット」「タスク分解」に従って対象を決める。
合意した設計・変更範囲・リスク・読み始める場所と、各タスクの完了条件・テストを本文に反映し、対象の設計状態を `draft` にする。

### Step 6: 詳細レビューと G2

`references/gates.md` に従って self-check を行い、high risk の場合だけ詳細レビューを行うかを聞く。
G2 で指摘の採否、最終承認、実装開始か引き継ぎかの回答を得る。

### Step 7: 実装を続行または引き継ぐ

同一セッションでの実装開始が選ばれた場合は、`../implement-plan/SKILL.md` を読み、チケット ID を入力にして従う。
引き継ぎが選ばれた場合は、working directory、チケット ID と URL、次に使う skill（`implement-plan`）を含む自己完結した引き継ぎ文を1つの fenced code block で提示し、実装や別 agent の起動を行わずに停止する。
子チケットに分けた場合は、子チケットの実装後に親チケットを渡してこのスキルを再開すると次の子チケットへ進むことを伝える。

## Report

チケットの URL、対象の子チケット、主要なユーザー判断、タスク概要、AI レビューの結果と採否、選んだ経路と理由を報告する。
