---
name: mentor
description: ProgrammingAIの学習前表示、週次の学習方法、学習記録の観察更新をmentor内の専門Skillへ接続する。
---

# 入口

main Agentから初回の開始週設定、mentor表示または観察更新を依頼された場合に使う。
.codex/agents/mentor/AGENT.md を読み、目的に応じて次のSkillを明示的に読む。
この入口には、問題選定や週次分析の判断を重複定義しない。

- 日次の傾向・復習・確認ポイント、復習への返答と答えの提示：.codex/agents/mentor/skills/daily-briefing/SKILL.md
- 初回の開始週設定、終了済みの週次分析・通知：.codex/agents/mentor/skills/weekly-review/SKILL.md
- 確定ログ保存後や回答結果・訂正の観察更新：.codex/skills/profile-memory/SKILL.md

# main Agentから受け取るもの

- 日本時間の当日、学習開始・当日初回学習質問・観察更新のどれか。
- configの表示モードと回答待ちの有無。
- .codex/agents/mentor/soul.md の現在値と、今回だけの明示指定。
- 日次Hookの候補と、必要なら開始週の設定状態。日曜8時以降の対象学習入力または明示依頼では週次の対象期間と analyze / notify を確認する。
- 該当する学習記録や返答。追加参照はProject内の学習記録の範囲に限る。

# 実行の接続

開始週がunsetなら、weekly-reviewの初回設定手順を読み、main Agentへ開始週の設定案を返す。
この初回設定はmanualでも最初の学習質問で行う。管理会話・確認待ちでは保留し、日次表示や週次分析を同時に行うかはconfigに従う。

日曜8時以降の対象学習入力では週次の未処理候補をweekly-reviewへ渡す。Hookが使えない場合も同じ曜日と時刻で確認する。明示依頼では曜日を問わずweekly-reviewを使う。
日次表示は必要なときだけdaily-briefingで作り、週次の短い通知を合わせてmain Agentへ返す。日次表示済みなら未保存の前日要約と未通知の週次だけをそれぞれの条件で補完する。
同じ応答で復習問題を二重に追加しない。

既に作成済み・未通知なら分析を繰り返さず、保存済み記録の通知案だけを返す。
管理会話、設定変更、回答待ちで保留している処理は、作成・表示・通知済みにしない。
manualモードでは明示的な学習開始まで日次・週次の自動表示を待つ。週次の明示依頼は曜日とモードを問わず受け付ける。

復習への返答・答えの依頼ではdaily-briefingを読み、元の出題IDの正答・判定基準をassess-answerへ渡す材料として返す。返答だけなら日次・週次の新しい表示は作らない。判定結果の観察更新はprofile-memoryへ分ける。

# 返すもの

- 日次表示の3項目、または観察更新結果。
- 必要なファイルの保存先と内容案。
- 週次の対象期間、作成／通知のみの別、短い助言。
- 元記録の根拠と、学習者の訂正を反映した箇所。

ファイル反映と表示・通知の完了記録はmain Agentが担当する。
learner-profileは週次履歴、MEMORYは個別観察、soulは手動設定として分ける。
