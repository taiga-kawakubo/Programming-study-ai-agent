#!/usr/bin/env ruby
# frozen_string_literal: true

require "date"
require "json"

module ProgrammingAI
  # 日本語の分析はdaily-briefing Skillが担当する。このhookは判定と通知だけを行う。
  class DailyRollupOnPrompt
    SKILL = ".codex/agents/mentor/skills/daily-briefing/SKILL.md"

    def initialize(root:, today:)
      @root = File.expand_path(root)
      @today = today
    end

    def self.today(env = ENV, now = Time.now)
      env.key?("PROGRAMMING_AI_TODAY") ? Date.iso8601(env.fetch("PROGRAMMING_AI_TODAY")) : now.getlocal("+09:00").to_date
    end

    def pending_work
      yesterday = @today - 1
      profile = "notebook/daily-learning-profiles/#{yesterday}.md"
      profile = nil unless exists?("learning-cases/#{yesterday}.md") && !exists?(profile)
      briefing = "notebook/mentor-briefings/#{@today}.md"
      body = exists?(briefing) ? File.read(File.join(@root, briefing)) : ""
      action = if !body.match?(/^briefing_status: ready$/)
                 "create"
               elsif !body.match?(/^displayed_on: #{@today}$/)
                 "display"
               end
      return nil unless profile || action

      { date: @today.to_s, daily_profile: profile, briefing: briefing, briefing_action: action }
    end

    def run
      work = pending_work
      return unless work

      context = [
        "ProgrammingAI日次処理の候補（まだ作成・表示済みではありません）: #{JSON.generate(work)}",
        "main Agentはconfigと回答待ち状態を確認し、学習開始または当日最初の学習質問のときにmentor経由で #{SKILL} を読んでください。",
        "管理・設定変更の会話や確認待ちでは実行・消化しません。分析とファイル反映はSkillとmain Agentが行い、元の質問への回答も続けてください。"
      ].join("\n")
      puts JSON.generate(hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: context })
    rescue StandardError => error
      warn "ProgrammingAI daily check skipped: #{error.class}: #{error.message}"
    end

    private

    def exists?(relative)
      File.file?(File.join(@root, relative))
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    root = ENV.fetch("PROGRAMMING_AI_PROJECT_ROOT", File.expand_path("../../..", __dir__))
    ProgrammingAI::DailyRollupOnPrompt.new(root: root, today: ProgrammingAI::DailyRollupOnPrompt.today).run
  rescue StandardError => error
    warn "ProgrammingAI daily check skipped: #{error.class}: #{error.message}"
  end
end
