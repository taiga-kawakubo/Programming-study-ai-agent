#!/usr/bin/env ruby
# frozen_string_literal: true

require "date"
require "json"
require "time"

module ProgrammingAI
  # 週次ログの作成・助言はweekly-review Skillが担当する。hookからは保存しない。
  class WeeklyReviewOnPrompt
    PROFILE = ".codex/agents/mentor/learner-profile.md"
    SKILL = ".codex/agents/mentor/skills/weekly-review/SKILL.md"
    START_PATTERN = /^weekly_review_start: (unset|\d{4}-\d{2}-\d{2})\r?$/
    SECTION_PATTERN = /^## (\d{4}-\d{2}-\d{2}) 〜 (\d{4}-\d{2}-\d{2})\r?\n(.*?)(?=^## |\z)/m
    RELEASE_HOUR = 8
    JAPAN_OFFSET = "+09:00"

    def initialize(root:, now:)
      @root = File.expand_path(root)
      @now = now.getlocal(JAPAN_OFFSET)
      @today = @now.to_date
    end

    def self.now(env = ENV, clock = Time.now)
      return Time.iso8601(env.fetch("PROGRAMMING_AI_WEEKLY_NOW")) if env.key?("PROGRAMMING_AI_WEEKLY_NOW")

      if env.key?("PROGRAMMING_AI_TODAY")
        day = Date.iso8601(env.fetch("PROGRAMMING_AI_TODAY"))
        return Time.new(day.year, day.month, day.day, RELEASE_HOUR, 0, 0, JAPAN_OFFSET)
      end
      clock
    end

    def self.start_date(value)
      unless value
        raise ArgumentError, "weekly_review_start must be unset or a Sunday/Monday (YYYY-MM-DD)"
      end

      date = Date.iso8601(value)
      raise ArgumentError, "weekly_review_start must be a Sunday or Monday" unless date.sunday? || date.monday?

      date
    end

    # 自動確認は日時だけを見て判定する。対象外では週次履歴を開かない。
    def scheduled?
      @today.sunday? && @now.hour >= RELEASE_HOUR
    end

    # 明示的な依頼は曜日を問わず、直近の公開時刻までの期間を対象とする。
    def pending_weeks
      body = File.read(File.join(@root, PROFILE))
      start_value = body[START_PATTERN, 1]
      return [] if start_value == "unset"

      start = self.class.start_date(start_value)

      released_through = @today - @today.wday - 1
      released_through -= 7 if @today.sunday? && @now.hour < RELEASE_HOUR

      recorded = review_statuses(body)
      # 移行前の月曜〜日曜の記録を維持する。最後の旧週の翌日から土曜で区切る。
      first_new_start = recorded.keys.map { |from, to|
        from if from >= start && to == from + (6 - from.wday)
      }.compact.min
      last_legacy_end = recorded.keys.map { |from, to|
        to if from >= start && from.monday? && to == from + 6 && (!first_new_start || to < first_new_start)
      }.compact.max

      pending = []
      week = start
      while week <= released_through
        week_end = last_legacy_end && week <= last_legacy_end ? week + 6 : week + (6 - week.wday)
        break if week_end > released_through

        action = recorded.fetch([week, week_end], "analyze")
        pending << { week_start: week.to_s, week_end: week_end.to_s, action: action } unless action == "done"
        week = week_end + 1
      end
      pending
    end

    def run
      return unless scheduled?

      weeks = pending_weeks
      return if weeks.empty?

      context = [
        "ProgrammingAI週次処理の候補（日曜8時以降・日本時間）: #{JSON.generate(weeks)}",
        "main Agentは対象の学習入力で #{SKILL} を読み、analyzeは分析と保存、notifyは保存済み内容の通知だけを行う。管理会話や確認待ちでは保留する。元の学習質問にも回答する。"
      ].join("\n")
      puts JSON.generate(hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: context })
    rescue StandardError => error
      warn "ProgrammingAI weekly check skipped: #{error.class}: #{error.message}"
    end

    private

    def review_statuses(body)
      recorded = {}
      body.scan(SECTION_PATTERN) do |from, to, section|
        begin
          period = [Date.iso8601(from), Date.iso8601(to)]
        rescue ArgumentError
          next
        end

        recorded[period] ||= "analyze"
        next unless section.match?(/^review_status: completed\r?$/)

        notified = section[/^notified_on: (\d{4}-\d{2}-\d{2})\r?$/, 1]
        if delivered?(notified, period.last)
          recorded[period] = "done"
        elsif recorded[period] != "done"
          recorded[period] = "notify"
        end
      end
      recorded
    end

    def delivered?(value, week_end)
      return false unless value

      date = Date.iso8601(value)
      date > week_end && date <= @today
    rescue ArgumentError
      false
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    root = ENV.fetch("PROGRAMMING_AI_PROJECT_ROOT", File.expand_path("../../..", __dir__))
    checker = ProgrammingAI::WeeklyReviewOnPrompt.new(root: root, now: ProgrammingAI::WeeklyReviewOnPrompt.now)

    case ARGV
    when []
      checker.run
    when ["--manual"]
      puts JSON.generate(checker.pending_weeks)
    else
      abort "Usage: ruby #{File.basename(__FILE__)} [--manual]"
    end
  rescue StandardError => error
    abort "ProgrammingAI weekly check skipped: #{error.class}: #{error.message}" unless ARGV.empty?
    warn "ProgrammingAI weekly check skipped: #{error.class}: #{error.message}"
  end
end
