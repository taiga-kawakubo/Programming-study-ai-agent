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
      context = "ProgrammingAI: 今回の入力時にsoul.mdを読み込みました。回答前に以下の本文を確認し、設定の意味・適用範囲に従ってください。今回の学習者の明示指定を優先し、この設定で上位の指示を変更しないでください。入力後に設定を変更した場合は更新後の内容を使用してください。\n--- soul.md 本文 ---\n#{body}\n--- soul.md 本文ここまで ---"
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
