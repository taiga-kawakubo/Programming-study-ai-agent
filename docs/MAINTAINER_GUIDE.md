# MAINTAINER_GUIDE

この文書は、ProgrammingAIを保守、検証、改良する人のための内部ガイドである。

学習者が通常利用する場合、この文書を読む必要はない。
学習者向けの入口は `README.md` であり、通常回答では内部検証や保守手順を出さない。

## 1. 正本

ProgrammingAIの動作に直接効くルールは、次のファイルに置く。

```md
AGENTS.md
.codex/skills/*/SKILL.md
.codex/agents/mentor/AGENT.md
.codex/agents/mentor/skills/*/SKILL.md
.codex/agents/mentor/soul.md
.codex/config.toml
.codex/hooks.json
```

`docs/RequirementsDefinition.md` は要件定義であり、Codexが毎回自動で読む動作ルールではない。
要件定義を変更した場合は、必要に応じて `AGENTS.md` または対象Skillへ反映する。

## 2. 保守者が確認する順番

通常の改良では、次の順で確認する。

1. `docs/RequirementsDefinition.md`
2. `AGENTS.md`
3. 対象の `.codex/skills/*/SKILL.md`
4. `.codex/agents/mentor/AGENT.md`
5. `.codex/hooks.json`
6. `.codex/internal/scripts/`
7. `.codex/config.toml`
8. `PROJECT_STRUCTURE.md`
9. `SMOKE_TEST.md`

不具合調査では、まず「どの責務の不具合か」を分ける。

| 症状 | 最初に見る場所 |
| --- | --- |
| 分類が違う | `.codex/skills/classifier/SKILL.md` |
| 参照範囲を勝手に読む | `.codex/skills/scope-reader/SKILL.md` と `AGENTS.md` |
| 回答の型が崩れる | 対象の回答Skill |
| Learning Caseへの一次記録が変 | `.codex/skills/learning-log-workflow/SKILL.md` |
| inbox/outboxのリンク集が変 | `.codex/internal/scripts/inbox_status_on_prompt.rb` と `learning-cases/YYYY-MM-DD.md` |
| 未完了メモが出ない | `.codex/hooks.json`、`.codex/internal/scripts/inbox_status_on_prompt.rb`、Learning Caseの `status` |
| ログ保存確認が変 | `.codex/skills/learning-log-workflow/SKILL.md` |
| mentor表示が出ない | `.codex/skills/mentor/SKILL.md` と `.codex/agents/mentor/AGENT.md` |
| 日次学習傾向やmentor-briefingsが作られない | daily_rollup_on_prompt.rb、daily-briefing Skill、main Agentの表示条件 |
| 週次記録・通知が出ない | weekly_review_on_prompt.rb、weekly-review Skill、learner-profileの開始週・完了・通知状態 |
| 説明スタイルが合わない | soul.mdの現在値と今回だけの指定、回答Skillへの受け渡し |
| config keyが読めない | `.codex/skills/config-guard/SKILL.md` と `.codex/config.defaults.toml` |

## 3. 全体接続

UserPromptSubmitの3つのcommand処理は独立しており、登録順どおりの完了には依存しない。

1. 日次hookが前日要約の未作成、当日メモの作成・表示状態を確認する。
2. 週次hookが日本時間で開始週以降の終了した月〜日を列挙し、未分析・未通知を確認する。
3. inbox hookがLearning Case正本から索引を再生成し、未完了を通知する。
4. main Agentがconfigとsoul.mdを読み、学習質問・学習開始か、管理会話かを区別する。
5. 表示対象で回答待ちがなければ、mentor入口Skillが週次Skillと日次Skillを明示的に読む。
6. main Agentが分析案を確認して保存し、日次3項目と必要な週次通知・助言を出す。元の学習質問への回答も続ける。
7. classifier、scope-reader、learning-log-workflow、回答Skillの通常の学習処理を行う。
8. 学習ログの直接保存、要約のみ、明示された事前確認はlearning-log-workflowに従う。保存・検証の成功後にCaseを更新し、観察はprofile-memory経由でmentor MEMORYへ反映する。

日次・週次hookはSkillの使用を促す情報だけを出力し、分析本文や処理済み状態を書かない。
管理会話や回答待ちでは候補を消化しない。学習前表示でhook通知がなくても成果物の状態を確認する。
manualモードは学習開始まで待つ。当日表示済みでも保存・週次通知だけが未完了なら次の学習入力で補完する。

## 4. 日本語判断表

ここは、保守時に「どの判断がどのSkillにあるか」を確認するための表である。
この表自体はAgent本体ではない。

### ConfigGuard

目的は、設定ファイルが読める状態か、設定値が許可された範囲に収まっているかを確認することである。

主な入力:

- `.codex/config.toml`
- `.codex/config.defaults.toml`
- config-defaults-providerのテンプレート

見ること:

- 必須keyが揃っているか。
- 値の型が合っているか。
- 許可値または範囲に収まっているか。
- ルートの専用設定と、Codex側の設定など管理外の項目を区別できているか。

基本分岐:

- 正常なら後続処理へ進む。
- 必須key不足は、修正候補を出して影響処理を止める。
- 型や許可値の誤りは、その設定を使う処理だけ止める。
- 用途未確認のルートkeyや専用keyの誤記は警告に留める。Codex側の設定を専用の定義にないという理由だけで警告せず、通常回答は影響がなければ続ける。

ProgrammingAI専用のconfig key（TOMLのルート）:

| key | 使う場所 | 役割 |
| --- | --- | --- |
| `mentor_start_advice_mode` | `AGENTS.md`、main Agent | mentor表示のタイミング |
| `agent_trace_mode` | `AGENTS.md` | Agent経路の表示粒度 |
| `scope_listing_max_depth` | scope-reader Skill | 明示されたディレクトリの一覧確認の最大深度 |

config-defaults-providerの初期テンプレートはファイルがない場合に使う。初期値には `[features] memories = false` も含めるが、このCodex側の項目を専用3項目のチェック定義へ混ぜない。
既存ファイルの修復では対象キーだけを変更し、他の値・項目・コメントを保つ。全体を初期テンプレートで置き換えたり、ルートのキーをテーブル内へ追記したりしない。
対象が明確な変更依頼・同意は承認として扱い、main Agentがその範囲だけを反映して読み直す。

config keyを増やす判断基準:

- `AGENTS.md`、Skill、hook、scriptのいずれかが、その値に応じて実際に分岐する。
- 変更しても、保存許可、明示範囲参照、秘密情報保護などの安全原則を壊さない。
- `.codex/config.defaults.toml` とRubyチェッカーで型、許可値、範囲を検証できる。
- 固定ルールや単なる分類語彙ではなく、運用上切り替える価値がある。

保存許可、明示範囲参照、秘密情報保護はconfig keyにしない。
これらはProgrammingAIの安全原則として、`AGENTS.md` とSkill本文に固定する。

### Classifier

目的は、学習者の質問を4分類へ分けることである。

分類は次の4つだけを使う。

```md
feature
unit
assess
error
```

判断基準:

- エラー、例外、失敗、動かない、テスト失敗が中心なら `error`。
- 正しいか、十分か、問題ないか、評価してほしいなら `assess`。
- コード一文、関数、メソッド、API、構文の意味が中心なら `unit`。
- 複数ファイル、機能全体、処理やデータの流れが中心なら `feature`。

注意:

- `summary` はログ化契機であり、質問分類にしない。
- `test` は技術領域または文脈であり、質問分類にしない。
- 複数に当てはまる場合は、最初に解くべき問題を優先する。

### ScopeReader

目的は、学習者が明示した範囲だけを参照し、指定外閲覧と秘密情報参照を防ぐことである。

参照できるもの:

- チャットに貼られた内容。
- 具体的に指定されたファイルや行番号。
- `scope_listing_max_depth` の範囲内で確認するディレクトリ一覧。

止めるもの:

- 指定されていない周辺ファイル。
- 曖昧な「このあたり全部」への詳細参照。
- `.env`、秘密鍵、API key、token、password、不要な個人情報。

曖昧な場合は、候補を出して確認する。
候補先の中身は先に読まない。

### LogWorkflow

目的は、プログラミング学習質問をLearning Caseへ一次記録し、保存の依頼・同意があれば直接保存する本文をmain Agentへ返すことである。要約のみ、明示された事前確認、保存拒否を区別する。

Learning Caseへ記録するもの:

- 質問分類。
- 質問した内容。
- つまずきの中核。
- 学習内容。
- 苦手種類候補。
- 観察パターン。
- 関連技術語。

基本フロー:

```md
Learning Caseへの一次記録
-> 回答と理解確認
-> 保存・ログ化の依頼、または必要な場合だけ保存提案への同意を待つ
-> Skillが公式資料を確認して本文と参考文献を作り、main Agentがlearning-logsへ直接保存
-> main Agentが本文と参考文献を読み直し、既存の検証scriptで必須項目を確認
-> Caseへ保存先と結果を反映し、mentorへ観察更新を依頼
-> 保存完了とファイルへのリンクを通知
```

注意:

- `ログ化して`、`保存して`、保存提案への同意は保存許可。本文の事前表示と追加の保存確認を標準手順にしない。
- `内容をまとめてほしい` だけならチャットで要約し、保存確認待ちを作らない。`まとめて保存して` は直接保存する。
- 本人が保存前の確認を求めた場合だけ候補を表示する。指定条件を満たし、既存の許可があれば再確認せず保存する。
- 対象が不明なら対象だけを確認する。理解の申告や別の問いへの同意は保存許可にしない。
- 保存前に同じCase・内容の既存ログを確認し、保存済みならリンクを返す。重複作成や既存ログの上書きをしない。
- 保存・検証の未完了は完了通知しない。成功後も理解確認待ちなどが残るCaseはin_progressを維持する。
- 保存拒否の場合は、確定ログと軽量メモを保存しない。
- 会話全文や不要なコード全文を保存しない。
- 方針変更だけで過去の保存待ちを一括保存しない。直接保存でも5つの管理情報と既存の本文テンプレートを使う。

hookとRubyは、入力後の候補表示・確認の順序を制御していない。この保存方針はAGENTS.mdとlearning-log-workflowの日本語定義で管理し、既存の保存形式チェックを使う。

参考文献の選定・対象バージョン・文言付きリンク・確認できない場合の扱いは、learning-log-workflow Skillに集約する。公式ページの本文と保存内容を照合し、未確認部分があれば本文と通知へ引き継ぐ。
既存の `validate_confirmed_log.rb` は先頭40行の管理情報5項目を調べるもので、公式性や内容の裏付けは検証しない。これらはmain Agentの資料確認で担保し、会話の検証ケースは `SMOKE_TEST.md` を使う。

### MentorMemory

目的は、Learning Caseと確定学習ログから苦手候補を抽出し、mentor Agentが使える形に整理することである。
苦手候補は技術領域の固定候補ではなく、Learning Caseに残る観察パターンの繰り返しを中心に判断する。

主な入力:

- `learning-cases/YYYY-MM-DD.md`
- `learning-logs/YYYY-MM-DD-NNN-日本語件名.md`
- `notebook/daily-learning-profiles/YYYY-MM-DD.md`
- `notebook/mentor-briefings/YYYY-MM-DD.md`
- `.codex/agents/mentor/MEMORY.md`

苦手種類:

```md
技術知識
構造理解
思考プロセス
```

判断基準:

- Learning Caseに `苦手種類候補`、`観察パターン`、`関連技術語` が残っているか。
- 同じ観察パターンが複数回出ているか。
- 関連技術語だけで同じ苦手と断定していないか。
- 1回なら内部観察、2回なら苦手候補、3回以上または複数日にまたがるなら苦手傾向候補として扱っているか。
- 同じ学習の要約や復習の再掲を重複して数えていないか。
- 週次履歴では観察と仮説を区別し、本人の訂正を優先しているか。
- 未回答やcompletedを習得の根拠にしていないか。
- 確信度 `中` または `高` を通常表示や復習候補に使う。
- 確信度 `低` は内部観察に留める。

## 5. 内部検証用Ruby

`.codex/internal/validation/ProgrammingAIAgent.rb` は、Projectの主要判断を実装する内部ハーネスではない。
現行構成では、設定値と保存済み分類ラベルの最小整合性を確認するチェッカーである。

このRubyは、学習者向け会話では案内しない。
保守者が設定値や保存済み分類ラベルの破損を確認する場合だけ使う。

確認できること:

- `.codex/config.toml` の必須key、型、許可値が壊れていない。
- 保存済みログやmentor MEMORYに4分類外の質問分類が混ざっていない。

確認できないこと:

- 実際の会話品質。
- 保存フローの全自動再現。
- mentorの判断が学習者に合っているか。
- 各Skillの文章が十分に分かりやすいか。
- Codex側の設定の妥当性。最小チェッカーの不明key警告だけで設定破損と判断せず、専用設定との区別はconfig-guardの定義で確認する。

## 6. Rubyファイルの記述方針

Rubyは日本語の文字列、コメント、識別子を扱える。
ただし、`.codex/internal/validation/ProgrammingAIAgent.rb` では、クラス名、メソッド名、変数名は英語のままにする。

理由は次の通りである。

- 既存コードと検索しやすさを揃えるため。
- エラー表示や失敗箇所を追いやすくするため。
- Ruby以外のツールやエディタで補完ずれを起こしにくくするため。

学習者へ表示する文言、Markdownの見出し、保守者向けコメントは日本語でよい。

## 7. 日次・週次hook/scriptの役割

| 場所 | 役割 |
| --- | --- |
| .codex/hooks.json | command型でsoul設定・日次・週次判定とinbox処理を登録 |
| .codex/internal/scripts/soul_on_prompt.rb | soul.md全文を読み取り、追加情報として渡す |
| .codex/internal/scripts/daily_rollup_on_prompt.rb | 前日要約と当日メモの未処理を通知 |
| .codex/internal/scripts/weekly_review_on_prompt.rb | 終了済みの週の未分析・未通知を通知 |
| .codex/internal/scripts/inbox_status_on_prompt.rb | 正本のstatusとmain_topicから索引を作り、未完了を通知 |
| .codex/agents/mentor/skills/daily-briefing/SKILL.md | 前日要約と、根拠付きの日次表示・復習を作成 |
| .codex/agents/mentor/skills/weekly-review/SKILL.md | 元記録を重複除外して週次履歴と助言を作成 |

hookのcommandは現在のフォルダから親へたどり、対象scriptのあるProjectを探す。Gitの導入・初期化は不要で、空白を含むProjectや子フォルダからも実行できる。scriptが見つからなければ何も変更せず終了する。Rubyは引き続き必要とする。

日付は実行ホストの設定に依存せず日本時間を使う。
テスト時だけPROGRAMMING_AI_TODAY（YYYY-MM-DD）とPROGRAMMING_AI_PROJECT_ROOTで日付と保存先を差し替えられる。
日次・週次scriptはファイルを更新しない。標準出力のhookSpecificOutput.additionalContextがmain Agentへの処理候補になる。

当日メモのbriefing_status: readyは本文の準備完了、displayed_onは表示日を表す。
週次節の期間見出しが対象週の識別子であり、review_status: completedが分析保存の完了、notified_onが通知日を表す。
未表示・未通知はpendingとする。単なるファイルや見出しの存在で完了と扱わない。
保存直前に同じ日・週の成果物を再確認し、途中の節を完成させる。保存済みの週を再度追記しない。
再作成の調査で成果物を削除せず、まず未完了の項目、本文と状態の矛盾を確認する。

開始週はlearner-profile.mdのweekly_review_startに置く。配布時はunsetとし、確認待ちのない初回の学習入力で、その時点の日本時間の週の月曜を設定する。初回対象週の分析は、その週が終了した翌月曜以降に行う。
週をまたいで不在でも開始週以降を週ごとに処理し、記録なしの週は材料なしと残す。
既存の旧形式の日次メモは、当日分だけSkillで更新し、過去記録や回答結果を一括で書き換えない。

## 8. 保存先の区別

| 場所 | 役割 |
| --- | --- |
| `learning-cases/` | 日付ごとの一次学習記録 |
| `learning-cases/inbox/` | `status: in_progress` のLearning Caseへの分野別リンク集 |
| `learning-cases/outbox/` | `status: completed` のLearning Caseへの分野別リンク集 |
| `learning-logs/` | 学習者の保存依頼・同意に基づく確定学習ログ |
| `notebook/` | daily-learning-profiles、mentor-briefings |
| `.codex/hooks.json` | Codex hookの登録 |
| `.codex/internal/scripts/` | hookから呼ぶ機械的な補助処理 |
| `.codex/agents/mentor/MEMORY.md` | 個別の観察、苦手分析、回答結果、訂正 |
| `.codex/agents/mentor/learner-profile.md` | 対象期間付きの週次履歴 |
| `.codex/agents/mentor/soul.md` | 学習者が手動で選ぶ説明スタイル |

ProgrammingAIの学習ログ保存先として、`~/.codex/memories/`、`.codex/memories/`、`extensions/ad_hoc/notes/` を使わない。

`notion-drafts/` は現行構成では使用しない。
`learning-cases/YYYY-MM-DD.md` が正本であり、inbox/outboxは自動生成のリンク集である。
リンク集を直接編集しても、次回のUserPromptSubmit hookで再生成される。
`learning-logs/` は確定学習ログ本体を直下に置く。
`learning-logs/inbox/` と `learning-logs/outbox/` は作らない。

## 9. 配布用テンプレートの取り扱い

この初期化版を他の人がコピーして使い始めるためのテンプレートとして扱う場合、Agent本体、Skill、設定、README、設計書、保守用検証ファイルだけを残す。

次の個人データは配布用テンプレートへ同期しない。

- `learning-cases/*.md`
- `learning-cases/inbox/*.md` と `learning-cases/outbox/*.md` のリンク集
- `learning-logs/*.md`
- `notebook/daily-learning-profiles/*.md`
- `notebook/mentor-briefings/*.md`
- `.codex/agents/mentor/learner-profile.md` 内の個人の週次履歴
- `.codex/agents/mentor/soul.md` 内の個人の設定値
- `.codex/agents/mentor/MEMORY.md` 内の具体的な苦手分析ログ
- `.git/` の履歴、端末固有のパス、利用者情報や実用時の検証結果

配布用テンプレートを更新する場合は、まずhook、script、実装、Skill、設定、ドキュメントだけを同期対象にし、学習者の学習内容が混ざっていないか確認する。
配布時のsoulは全項目を普通にし、週次履歴は空にしてweekly_review_startをunsetに戻す。開始週はコピー先で初めて学習するときに設定する。
元の実用Projectの記録は変更せず、初期化は新しい配布用フォルダだけで行う。

## 10. mentor Agent

mentorの責務と担当Skillは .codex/agents/mentor/AGENT.md、呼び出しの入口は .codex/skills/mentor/SKILL.md とする。
ネストしたSkillは自動発見を前提とせず、入口に書かれたパスから読む。
分析結果はmain Agentへ返し、保存・通知はmain Agentが行う。

MEMORYは個別観察、learner-profileは週次履歴、soulは手動設定として分ける。
週次分析は説明スタイルの変更を提案できるが、soulの現在値を自動更新しない。
学習者が継続変更を明示した場合だけmain Agentが該当項目を更新する。その場の指定は回答にだけ適用する。
通常回答の4つのSkillもsoulを参照し、ヒント・図解・説明の詳しさを別々に適用する。

## 11. 検証

設定値と保存済み分類ラベルを確認する場合は、次を実行する。

```sh
ruby .codex/internal/validation/ProgrammingAIAgent.rb test
```

日次処理scriptの構文を確認する場合は、次を実行する。

```sh
ruby -c .codex/internal/scripts/daily_rollup_on_prompt.rb
ruby -c .codex/internal/scripts/weekly_review_on_prompt.rb
ruby -c .codex/internal/scripts/inbox_status_on_prompt.rb
ruby .codex/internal/validation/mentor_hooks_test.rb
```

合格した場合、次のような結果になる。

```md
PASS: ProgrammingAI config, classification, status, and log location validation
```

最小チェッカーは、保存フローを自動生成したり、Learning Caseを作成したりしない。
mentor_hooks_testは一時ディレクトリで日付境界、未処理週、作成と通知の分離、4つの登録済みhookの接続を検証する。本番の学習記録を変更しない。
保存やmentor更新の判断は、`AGENTS.md` とSkill本文を読んで確認する。

手動の代表シナリオ確認は `SMOKE_TEST.md` を使う。
通常回答の理解確認はAGENTS.md「理解確認」が正本であり、4つの回答Skillが参照する。日次の復習はdaily-briefingが担当し、Qの初回表示と回答後のA表示を分ける。正答と判定基準は既存のmentor-briefingsに内部記録し、mainがassess-answerへ渡して出題IDに回答結果・正答提示を記録する。HTMLの折りたたみを使わず、Ruby hookのready/displayed_on判定は変更しない。旧メモは表示時にQと内部Aを分けて読み、過去記録を一括変換しない。日次復習だけの返答では追加の理解確認を出さない。通常回答の理解確認の形式は今回の日次変更に含めない。
理解確認を改良する際は、まず一時Projectの候補定義に過去の質問から作った入力を与え、実際の回答を確認する。想定する生成文をテスト担当へ渡さず、別事例・説明済みの知識・短い記述・正答の基準・返答の記録を点検する。文言一致やRubyの成功だけで会話テストの合格にしない。
合格した候補と実用側へ反映する定義が同一であること、実用の学習記録と設定値をテストで変更していないことも確認する。

## 12. 旧Rubyハーネスからの変更

以前の構成では、Rubyハーネスが分類、回答、保存、mentor更新を広く再現していた。
現行構成では、その役割を縮小し、Rubyは最小チェッカー、日付・状態の判定、inbox索引の生成に限る。傾向分析と問題作成は日本語Skillで行う。

削除した旧補助スクリプトは、現行運用では使用しない。
旧Rubyハーネス時代の検証ログは、現行構成と混同しやすいため削除済み。

## 13. 学習者向けに出してはいけないもの

通常の学習者向け回答では、次を出さない。

- 内部検証用ファイルの実行手順
- 保守者向けの検証手順
- Project内部の実装言語名
- 学習者が入力する必要のない専門的な操作

学習者には、Codexアプリで質問すれば使えるAgentとして案内する。

## 14. 改良時の確認

改良後は、次を確認する。

1. `README.md` が学習者向けのままになっている。
2. `AGENTS.md` がCodex用の運用指示として読める。
3. 対象Skillが責務外の処理を持っていない。
4. 学習者向け入口に内部検証手順が出ていない。
5. 参照範囲、ログ化確認、苦手傾向のルールが崩れていない。
6. 最小チェッカーがPASSする。



## soul設定の受け渡し

UserPromptSubmitのsoul_on_prompt.rbは、スクリプトの場所からProjectを求め、soul.md全文をadditionalContextで渡す。additionalContextLimit: 0で全文を渡すため、ファイル増大時は入力処理量に注意する。設定の解釈・保存・分析は行わない。読み込み失敗時は直接確認と既存の普通への対応を促す。main Agentは今回の明示指定を優先し、hook未実行時は直接読み、入力後の設定変更では更新後を使用する。hookの追加・変更後はCodex側で信頼確認が必要な場合がある。
