# PROJECT_STRUCTURE

| 場所 | 何のためにあるか | 誰が更新するか | 学習者が編集してよいか |
| --- | --- | --- | --- |
| README.md | 利用者向けの入口と使い方を説明する | main Agentまたは保守者 | 原則いいえ |
| docs/ | 要件定義書、保守ガイドなどを置く | main Agentまたは保守者 | 原則いいえ |
| AGENTS.md | AgentとサブAgentの責務を説明する | main Agentまたは保守者 | 原則いいえ |
| PROJECT_STRUCTURE.md | ディレクトリと主要ファイルの役割を説明する | main Agentまたは保守者 | 原則いいえ |
| SMOKE_TEST.md | 最小フローと統合確認の手順を記録する | main Agentまたは保守者 | 原則いいえ |
| .codex/hooks.json | UserPromptSubmit hookに日次・週次の判定とsoul読込を登録する | main Agentまたは保守者 | 原則いいえ |
| .codex/internal/scripts/ | hookから実行する機械的な補助scriptを置く | main Agentまたは保守者 | 原則いいえ |
| .codex/internal/validation/ | 設定値と保存済み分類ラベルの整合性を確認する最小チェッカーを置く | main Agentまたは保守者 | 原則いいえ |
| learning-cases/ | 日付ごとの一次学習記録を置く | main Agent | 原則いいえ |
| learning-logs/ | 確定学習ログを直下に置く | main Agent | 修正が必要な場合のみ |
| notebook/ | 日次傾向とmentor-briefingsを置く | main Agent | 訂正はchatで伝える |
| .codex/config.toml | 実際の設定値 | main Agentまたは学習者 | はい |
| .codex/config.defaults.toml | 設定チェック定義 | main Agentまたは保守者 | 原則いいえ |
| .codex/skills/ | Skill本文 | main Agentまたは保守者 | 原則いいえ |
| .codex/agents/mentor/ | mentorの定義・観察・週次履歴・手動設定・専門Skillを置く | main Agentまたは保守者 | soul.mdの現在値は編集可 |

## 日次・週次処理の役割

日次・週次処理は、成果物内の完了・表示・通知の記録で処理済みかどうかを判断する。専用の状態ディレクトリは作らない。

主に次の内容を扱う。

| 場所 | 役割 |
| --- | --- |
| `.codex/hooks.json` | 入力時に日次・週次の判定とsoul読込を呼び出す |
| `.codex/internal/scripts/daily_rollup_on_prompt.rb` | 前日要約の未作成、当日メモの未作成・未表示をmain Agentへ伝える |
| `.codex/internal/scripts/weekly_review_on_prompt.rb` | 日本時間の日曜8時以降の入力で終了済みの日〜土の未処理候補を伝える |
| `.codex/internal/scripts/weekly_review.rb` | 開始週を初期設定し、レビューのJSONを検証してERBで保存する。対象期間の通知日も記録する |
| `.codex/agents/mentor/skills/weekly-review/templates/weekly_review.md.erb` | 週次レビューの見出しと並び順を定義する |
| `notebook/daily-learning-profiles/YYYY-MM-DD.md` | 前日のLearning Caseから作成した日次学習傾向 |
| `notebook/mentor-briefings/YYYY-MM-DD.md` | その日の学習開始時にmentorが読む学習前メモ |

分析本文は日本語Skillが作り、main Agentが保存する。日次・週次hookはファイルを書かない。
学習ケースは `learning-cases/`、確定ログは `learning-logs/`、日次傾向と学習前メモは `notebook/`、観察と週次履歴は `.codex/agents/mentor/` に保存する。

## 質問別の一次記録
`.codex/internal/scripts/learning_case.rb` が `.codex/skills/learning-log-workflow/templates/learning_case.md.erb` を使って1件を生成し、main Agentが日付別の正本に追記する。mentor/rulesには設計練習・一日の復習・設定変更の詳細を置く。

確定学習ログのファイル名は `YYYY-MM-DD-NNN-日本語件名.md` を基本にする。

## `.codex/agents/mentor/` の役割

`.codex/agents/mentor/` は、mentorだけを独立Agentとして扱うための場所である。

| 場所 | 役割 |
| --- | --- |
| `.codex/agents/mentor/AGENT.md` | mentor Agentの責務、入力、出力、保存権限を説明する |
| `.codex/agents/mentor/MEMORY.md` | learning-casesとlearning-logsから抽出した苦手分析ログを保存する |
| `.codex/agents/mentor/learner-profile.md` | 日〜土の週次分析を期間付きで追記する。旧形式の履歴も保持する |
| `.codex/agents/mentor/soul.md` | 手動の説明スタイル。通常回答とmentorが共通で読む |
| `.codex/agents/mentor/skills/daily-briefing/SKILL.md` | 根拠付きの日次傾向、正答のある復習1問を作る |
| `.codex/agents/mentor/skills/weekly-review/SKILL.md` | 元記録の重複を除き、週次履歴と学習方法を提案する |

入口の `.codex/skills/mentor/SKILL.md` が担当Skillを明示して読み込む。

## 配布用テンプレートの初期状態

`ProgrammingStudyAiAgent` を他の人がコピーして使い始めるための初期テンプレートとして扱う場合、Agent本体、Skill、設定、README、設計書、保守用検証ファイルを残す。

一方で、次のような個人の学習内容や進行状態は配布用テンプレートに残さない。

- `learning-cases/*.md`
- `learning-logs/*.md`
- `notebook/daily-learning-profiles/*.md`
- `notebook/mentor-briefings/*.md`
- `.codex/agents/mentor/learner-profile.md` 内の個人の週次履歴
- `.codex/agents/mentor/soul.md` 内の個人の設定値（配布時は普通へ戻す）
- `.codex/agents/mentor/MEMORY.md` 内の具体的な苦手分析ログ

配布用テンプレートを更新するときは、学習者個人のログを同期しない。
配布時は週次履歴を空にし、weekly_review_start を unset にする。初回学習時に開始週を設定する。Git履歴は含めない。
hook、script、分類ガード、Skill、設計書、内部検証ハーネスなど、Agentの仕組みに関する変更だけを反映する。

## 要件定義と保守ガイド

`docs/RequirementsDefinition.md` は、ProgrammingAIの課題意識、目的、満たすべき要件を確認する文書である。
保守時の全体接続、確認順序、判断表、検証方法は `docs/MAINTAINER_GUIDE.md` にまとめる。
`.codex/internal/validation/ProgrammingAIAgent.rb` は、設定値と保存済み分類ラベルの最小整合性を確認する補助として扱う。
