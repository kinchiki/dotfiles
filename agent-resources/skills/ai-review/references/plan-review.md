# Plan Review

## Review packet

次を一時ファイルに書き、wrapper の `--prompt-file` に渡す。
`--inspect-file` には plan.md の絶対パスを渡す。

- plan.md の絶対パスと最新の全文
- 元ソースの参照先、またはユーザー依頼の抜粋
- planner が調査した path と既存 pattern
- plan.md の `## AIレビュー` で見送り済みの指摘
- `test-selection-policy.md` の本文
- 下の reviewer への指示

`change-necessity-policy.md` の本文、inspection 指示、出力契約は wrapper が追加するため含めない。

## Reviewer への指示

- 元ソース、plan.md の `## 要件`、`### ユーザー判断` を source of truth とする。
- `### ユーザー判断` はユーザーの決定である。具体的な安全性、データ損失、実装不可能、要件違反、repository constraint の根拠がない限り、その変更やユーザーが維持を明示した挙動の変更を提案しない。
- sliced の場合は対象スライスだけを扱い、`outline` のスライスのタスクを指摘しない。
- 見送り済みの指摘を再提起しない。
- P1 / P2 には元ソース、plan.md、または調査したコードの根拠を含め、各指摘に対象のセクションまたは ID（AC、D、A、T など）を示す。
- 次の問題を探す。
  - 受入基準（sliced では対象スライスの delivers）を満たさない設計、どのタスクの `implements` にも含まれない受入基準
  - 決定事項同士の矛盾、決定事項に反する設計やタスク、やらないことへの逸脱
  - ユーザー判断が必要なのに `### AI判断` で決めている判断、どこにも記録されていない判断
  - 調査したコードや既存 pattern と食い違う前提
  - data flow、auth / permission、background job、API、migration、互換性、運用特性の見落とし
  - `## 変更面` の宣言漏れ、宣言した面を実装するタスクの欠落、`## 展開順` の誤りや欠落
  - タスクの順序と依存関係（sliced ではスライスの独立性と blocked_by）
  - テスト範囲、lint / test command、観測可能な `done_when` の不足
  - まれなケースへの専用処理、scope creep、不要な抽象化
  - fresh session で実行できない記述（entry point、既存 pattern、`done_when` で判断し、想定変更箇所は非拘束として扱う）
