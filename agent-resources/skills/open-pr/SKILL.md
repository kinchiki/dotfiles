---
name: open-pr
description: >-
  現在ブランチを push して GitHub PR を作成するときに使う。implement-plan / commit-changes からの引き継ぎも扱う。
  未コミット差分は commit-changes へ渡し、push・PR 作成はユーザー確認後に行う。
---

# open-pr

既に commit 済みの branch を push し、チームの期待に沿った pull request を作るスキル。
`prepare-implementation` → `implement-plan` → `commit-changes` → `open-pr` の最後の段階として使える。

## Scope

- 現在 branch を remote に push する。
- GitHub PR を作成する。
- PR URL を報告する。
- stage、commit、amend、rebase、commit grouping は行わない。
- 未コミット差分がある場合は `commit-changes` を使い、local commit 作成後にこの skill を再開する。

## Resources

- `references/pr-body-template.md`: PR body を作成する前に読む。repo 固有 template がない場合は template 部分も使う。

## PR descriptionの書き方

PR description の方針は `references/pr-body-template.md` の「PR descriptionの書き方」を正典とする。
repo 固有 template がある場合も、その構成を維持しながら同じ方針で本文を作成する。

## Hard constraints

- repo 固有の PR skill や PR template がある場合は、それを優先する。
- default branch から PR を作らない。
- working tree が dirty の場合は `commit-changes` を使って local commit を作成し、clean になったことを確認してから再開する。
- push と PR 作成（自分への割り当てを含む）の前にユーザー確認を取る。
- PR assignee ログイン中のユーザー `"@me"` を指定する。
- コマンド出力は、PR URL、title、失敗要点だけを報告する。

## Workflow

### Step 0: Prefer project conventions

- `.claude/skills/open-pr/local.SKILL.md` など、repo 固有の PR skill があるか確認する。
- `.github/pull_request_template.md` がある場合は、その template を使う。
- repo に明文化された convention がある場合は、この generic skill より優先する。

### Step 1: Sanity-check the branch

- 現在 branch が feature branch であることを確認する。
- `git status --short` で working tree を確認する。
- 未コミット差分がある場合は `../commit-changes/SKILL.md` を読み、その workflow に従って commit を作成する。
- `commit-changes` 完了後に `git status --short` を再実行し、clean なら次へ進む。dirty が残る場合は停止して理由を報告する。
- target base branch に対して ship する commit があることを確認する。
- standalone invocation で lint / test が未確認なら、publish 前に実行するかユーザーに確認する。

```bash
git branch --show-current
git status --short
```

### Step 2: Push and open the PR

#### Codex

GitHub コネクタの `get_repo` で対象リポジトリと既定ブランチ、`get_user_login` で担当者を確認する。
承認時に origin の push 先、ブランチ名、`git rev-parse HEAD` の SHA を確認して記録する。
承認後、通常ターミナルで対象リポジトリから `git push -u origin HEAD` を実行するようユーザーに依頼する。
push 済みなら再実行は不要とする。

push 先の OWNER/REPO を使い、`fetch` で `https://api.github.com/repos/OWNER/REPO/branches?per_page=100&page=1` を必要なページまで取得し、対象ブランチの `commit.sha` を確認する。
承認時・現在のローカル HEAD・push 先のブランチと SHA が一致しない場合や確認できない場合は、PR を作成せず停止する。

`create_pull_request` に対象リポジトリ、base、head、title、body を渡す。
作成した PR 番号を `issue_number` に指定し、`add_issue_assignees` で確認済みのログイン名を追加する。
割り当てだけが失敗した場合も PR を再作成せず、作成済み URL と失敗要点を報告する。

#### Claude Code

ユーザー確認後、`git push` と `gh pr create` を別々のコマンド呼び出しで実行する。

```bash
git push -u origin HEAD
```

```bash
gh pr create --base <default-branch> --title "<title>" --body "<body>" --assignee "@me"
```

#### 共通の作成方針

- Title は repo の通常言語に合わせて簡潔に書く。
- Title は `<チケット名> <実装内容概要>` の形式で書く。
- team が日本語で PR を書く場合は日本語にする。
- ticket key を title に含める convention がある場合は `<チケット名>` に反映し、なければ `<チケット名> ` は空にする。
- Body は plan と ticket を参照し、`references/pr-body-template.md` の方針に沿って必要な内容だけを書く。
- `.github/pull_request_template.md` がある場合は、generic body ではなく template を埋める。
- repo 固有 template がない場合は `references/pr-body-template.md` の template を使う。

### Step 3: Report

Codex では `get_pr_info`、Claude Code では下記の `gh pr view` で作成結果を確認する。
日本語で次を報告する。

- PR URL
- PR title
- 何を publish したかの 1 行 recap
- follow-up が必要なら `open-pr-followup` が次 step であること

```bash
gh pr view --json url,title
```
