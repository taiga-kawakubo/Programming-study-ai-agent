#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"

module ProgrammingAI
  # 日本語の設定をそのまま渡す。設定の解釈・変更・保存は行わない。
  class SoulOnPrompt
    def initialize(root:)
      @path = File.join(File.expand_path(root), ".codex/agents/mentor/soul.md")
    end

    def run
      body = File.read(@path, encoding: "UTF-8")
      raise EncodingError unless body.valid_encoding?
      context = "ProgrammingAI soul.md（今回の学習者の明示指定を優先。変更時は更新後を参照）\n#{body}"
      emit(context)
    rescue SystemCallError, EncodingError
      emit("ProgrammingAI: soul.mdを読み込めませんでした。main Agentは直接の読み取りを試し、確認できない項目は既存の規則に従い普通として扱い、一言知らせてください。ファイルは自動修復しません。")
    end

    private

    def emit(context)
      puts JSON.generate(hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: context })
    end
  end
end

if $PROGRAM_NAME == __FILE__
  ProgrammingAI::SoulOnPrompt.new(root: File.expand_path("../../..", __dir__)).run
end
