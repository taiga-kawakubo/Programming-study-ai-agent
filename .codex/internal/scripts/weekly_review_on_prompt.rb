#!/usr/bin/env ruby
# frozen_string_literal: true

require "date"
require "json"

module ProgrammingAI
  # 週次ログの作成・助言はweekly-review Skillが担当する。hookからは保存しない。
  class WeeklyReviewOnPrompt
    PROFILE = ".codex/agents/mentor/learner-profile.md"
    SKILL = ".codex/agents/mentor/skills/weekly-review/SKILL.md"

    def initialize(root:, today:)
      @root = File.expand_path(root)
      @today = today
    end

    def self.today(env = ENV, now = Time.now)
      env.key?("PROGRAMMING_AI_TODAY") ? Date.iso8601(env.fetch("PROGRAMMING_AI_TODAY")) : now.getlocal("+09:00").to_date
    end

    def pending_weeks
      body = File.read(File.join(@root, PROFILE))
      start_value = body[/^weekly_review_start: (unset|\d{4}-\d{2}-\d{2})$/, 1]
      raise ArgumentError, "weekly_review_start must be unset or a Monday (YYYY-MM-DD)" unless start_value

      this_monday = @today - (@today.cwday - 1)
      if start_value == "unset"
        return [{ week_start: this_monday.to_s, week_end: (this_monday + 6).to_s, action: "initialize" }]
      end

      week = Date.iso8601(start_value)
      raise ArgumentError, "weekly_review_start must be a Monday" unless week.monday?

      # 見出しを対象週の識別子にする。開始週より前は自動でさかのぼらない。
      completed = {}
      body.scan(/^## (\d{4}-\d{2}-\d{2}) 〜 (\d{4}-\d{2}-\d{2})\n(.*?)(?=^## |\z)/m) do |from, to, section|
        next unless section.match?(/^review_status: completed$/)

        notified = section[/^notified_on: (\d{4}-\d{2}-\d{2})$/, 1]
        completed[[from, to]] = delivered?(notified, to) ? "done" : "notify"
      end

      pending = []
      while week < this_monday
        period = [week.to_s, (week + 6).to_s]
        action = completed.fetch(period, "analyze")
        pending << { week_start: period[0], week_end: period[1], action: action } unless action == "done"
        week += 7
      end
      pending
    end

    def run
      weeks = pending_weeks
      return if weeks.empty?

      context = [
        "ProgrammingAI週次処理の候補（日本時間、月〜日）: #{JSON.generate(weeks)}",
        "main Agentはmentor経由で #{SKILL} を読み、初回設定または次の学習前表示で必要な処理を判断してください。",
        "initializeは開始週の未設定を示します。確認待ちのない最初の学習開始・学習質問で、その時点の日本時間の週の月曜をweekly_review_startへ設定してください。manualでも開始週だけは設定し、未終了の週の分析は作りません。",
        "analyzeは元記録の重複を除いて週次分析し、#{PROFILE} に追記する候補です。notifyは保存済み記録の通知だけを行い、分析を重複作成しません。",
        "管理・設定変更の会話や確認待ちでは処理済みにしません。main Agentが保存・通知を担当し、soul.mdは変更しません。"
      ].join("\n")
      puts JSON.generate(hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: context })
    rescue StandardError => error
      warn "ProgrammingAI weekly check skipped: #{error.class}: #{error.message}"
    end

    private

    def delivered?(value, week_end)
      return false unless value

      date = Date.iso8601(value)
      date > Date.iso8601(week_end) && date <= @today
    rescue ArgumentError
      false
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    root = ENV.fetch("PROGRAMMING_AI_PROJECT_ROOT", File.expand_path("../../..", __dir__))
    ProgrammingAI::WeeklyReviewOnPrompt.new(root: root, today: ProgrammingAI::WeeklyReviewOnPrompt.today).run
  rescue StandardError => error
    warn "ProgrammingAI weekly check skipped: #{error.class}: #{error.message}"
  end
end
