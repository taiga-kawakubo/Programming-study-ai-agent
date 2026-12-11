# frozen_string_literal: true
require "erb"
require "json"
require "date"

module ProgrammingAI
  module LearningCase
    TEMPLATE = File.expand_path("../../skills/learning-log-workflow/templates/learning_case.md.erb", __dir__)
    FIELDS = %w[case_id main_topic related_terms classification].freeze
    BODY = %w[分類理由 質問内容 学習内容 つまずき 苦手種類候補 観察パターン 関連技術語 理解確認 回答結果 ヒント利用状況].freeze
    CLASSES = %w[feature unit assess error].freeze
    START = "<!-- metadata:start -->"
    STOP = "<!-- metadata:end -->"
    HEADING = /\A## (\d{4}-\d{2}-\d{2}-\d{3}) \S/
    module_function

    def visible(text)
      fence = nil
      text.lines(chomp: true).reject do |line|
        if fence
          fence = nil if line.match?(/\A {0,3}#{Regexp.escape(fence[0])}{#{fence.size},}\s*\z/)
          true
        elsif (opening = line[/\A {0,3}(`{3,}|~{3,})/, 1])
          fence = opening
        end
      end
    end

    def validate(data)
      FIELDS.each { |k| raise ArgumentError, k unless data[k].is_a?(String) && !data[k].strip.empty? && !data[k].match?(/[\r\n]/) }
      id = data["case_id"]
      raise ArgumentError, "case_id" unless id.match?(/\A\d{4}-\d{2}-\d{2}-\d{3}\z/) && Date.iso8601(id[0,10])
      raise ArgumentError, "classification" unless CLASSES.include?(data["classification"])
      data
    end

    # 旧形式はそのまま残し、新形式の明示範囲だけを読む。
    def records(text)
      lines = visible(text)
      rows = []
      block = id = nil
      seen = {}
      lines.each_with_index do |line, i|
        if line == START
          id = i > 0 && lines[i-1][HEADING, 1]
          raise ArgumentError, "管理情報の開始位置" unless id && !block
          block = {}
        elsif line == STOP
          raise ArgumentError, "見出しとIDの不一致" unless block && id == block["case_id"]
          raise ArgumentError, "IDの重複" if seen[id]
          seen[id] = true
          rows << validate(block)
          block = nil
        elsif block
          key, value = line.split(": ", 2)
          raise ArgumentError, "管理項目の重複または不正" unless FIELDS.include?(key) && !block.key?(key)
          block[key] = value
        end
      end
      raise ArgumentError, "管理情報の終了位置" if block
      rows
    end

    def render(data)
      validate(data)
      (BODY + ["title"]).each { |key| raise ArgumentError, key unless data[key].is_a?(String) && !data[key].strip.empty? }
      raise ArgumentError, "title" if data["title"].match?(/[\r\n]/)
      raise ArgumentError, "苦手種類候補" unless %w[技術知識 構造理解 思考プロセス 未確認].include?(data["苦手種類候補"])
      text = ERB.new(File.read(TEMPLATE), trim_mode: "-").result(binding)
      raise ArgumentError, "管理情報" unless records(text).size == 1
      text
    end
  end
end

# main Agent が保存する。標準入力から検証済みの1件だけ出力。
if $PROGRAM_NAME == __FILE__
  puts ProgrammingAI::LearningCase.render(JSON.parse(STDIN.read))
end
