# frozen_string_literal: true
require "erb"
require "json"
require "date"
require "digest"
require "fileutils"
require "tempfile"

module ProgrammingAI
  module LearningCase
    TEMPLATE = File.expand_path("../../skills/learning-log-workflow/templates/learning_case.md.erb", __dir__)
    FIELDS = %w[case_id main_topic related_terms classification].freeze
    BODY = %w[分類理由 質問内容 学習内容 つまずき 苦手種類候補].freeze
    CLASSES = %w[feature unit assess error].freeze
    START = "<!-- metadata:start -->"
    STOP = "<!-- metadata:end -->"
    HEADING = /\A## (\d{4}-\d{2}-\d{2}-\d{3}) \S/
    module_function

    def visible(text)
      visible_lines(text).map(&:first)
    end

    def visible_lines(text)
      fence = nil
      text.lines(chomp: true).each_with_index.reject do |line, _index|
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


    ROOT = File.expand_path("../../..", __dir__)
    NON_CASE_REASONS = %w[progress management daily_review other].freeze

    def turn_key(data)
      ids = %w[session_id turn_id].map do |field|
        value = data.fetch(field)
        raise ArgumentError, field unless value.is_a?(String) && value.match?(/\A[A-Za-z0-9_-]{1,128}\z/)
        value
      end
      Digest::SHA256.hexdigest(ids.join(":"))
    end

    def receipt_path(key)
      File.join(ROOT, "learning-cases", ".turn-receipts", "#{key}.json")
    end

    def read_receipt(key)
      path = receipt_path(key)
      JSON.parse(File.read(path)) if File.file?(path)
    end

    # 先に対象を記録し、保存後はCase内の印で実際の書き込みを判定する。
    def write_receipt(key, receipt)
      path = receipt_path(key)
      FileUtils.mkdir_p(File.dirname(path), mode: 0700)
      Tempfile.create("receipt", File.dirname(path)) do |file|
        file.write(JSON.generate(receipt))
        file.close
        File.rename(file.path, path)
      end
    end

    def case_path(id)
      raise ArgumentError, "case_id" unless id.is_a?(String) && id.match?(/\A\d{4}-\d{2}-\d{2}-\d{3}\z/) && Date.iso8601(id[0, 10])
      "learning-cases/#{id[0, 10]}.md"
    end

    def case_section(text, id)
      lines = visible(text)
      start = lines.index { |line| line[HEADING, 1] == id }
      return [] unless start

      lines.drop(start + 1).take_while { |line| !HEADING.match?(line) }
    end

    def marker(key, mode)
      "<!-- learning-case-turn: #{key} #{mode} -->"
    end

    def recorded?(key, receipt)
      return false unless receipt
      return true if NON_CASE_REASONS.include?(receipt["reason"])

      path = File.join(ROOT, case_path(receipt.fetch("case_id")))
      return false unless File.file?(path)

      section = File.open(path, "r:UTF-8") do |file|
        file.flock(File::LOCK_SH) or raise IOError, "Learning Caseのロックに失敗"
        case_section(file.read, receipt.fetch("case_id"))
      end
      mode = receipt["mode"]
      index = section.index(marker(key, mode))
      return false unless index
      return true if mode == "append"

      line = section[index + 1]
      line && Digest::SHA256.hexdigest(line) == receipt["reply_digest"]
    end

    def with_turn_lock(data)
      return yield unless data.key?("session_id") || data.key?("turn_id")

      path = receipt_path(turn_key(data))
      FileUtils.mkdir_p(File.dirname(path), mode: 0700)
      File.open("#{path}.lock", File::WRONLY | File::CREAT, 0600) do |lock|
        lock.flock(File::LOCK_EX) or raise IOError, "ターンのロックに失敗"
        yield
      end
    end

    def ensure_same_receipt(key, receipt)
      previous = read_receipt(key)
      raise ArgumentError, "このターンには別の処理結果が登録済みです" if previous && previous != receipt
    end

    def mark_out_of_scope(data)
      key = turn_key(data)
      reason = data["reason"]
      raise ArgumentError, "reason" unless NON_CASE_REASONS.include?(reason)
      raise ArgumentError, "保存先が登録済み" if read_receipt(key)&.key?("case_id")

      write_receipt(key, { reason: reason })
      { status: "out_of_scope", reason: reason }
    end

    def prompt_hook(data)
      turn_key(data)
      { hookSpecificOutput: {
        hookEventName: "UserPromptSubmit",
        additionalContext: "Learning Case確認用 session_id=#{data.fetch('session_id')} turn_id=#{data.fetch('turn_id')}"
      } }
    end

    def stop_hook(data)
      return {} if data["session_id"].nil? || data["turn_id"].nil?

      key = turn_key(data)
      return {} if recorded?(key, read_receipt(key))

      message = "今回のLearning Case処理を確認できませんでした。"
      return { systemMessage: message } if data["stop_hook_active"] == true

      { decision: "block", reason: "#{message} 元の入力を確認してください。session_id=#{data.fetch('session_id')} turn_id=#{data.fetch('turn_id')}。記録対象なら既存記録を確認し、保存または元Caseへの返答追記を完了してください。対象外の場合は区分を記録してください。応答は作り直さず、保存処理だけ確認してください。" }
    end

    def sync_content(file, text)
      file.write(text)
      file.flush
      file.fsync
    end

    def append(data)
      text = render(data)
      id = data.fetch("case_id")
      path = case_path(id)
      key = turn_key(data) if data.key?("session_id") || data.key?("turn_id")
      receipt = { "case_id" => id, "mode" => "append" }
      ensure_same_receipt(key, receipt) if key

      File.open(File.join(ROOT, path), File::RDWR | File::CREAT, encoding: "UTF-8") do |file|
        file.flock(File::LOCK_EX) or raise IOError, "Learning Caseのロックに失敗"
        existing = file.read
        if key && case_section(existing, id).include?(marker(key, "append"))
          write_receipt(key, receipt)
          return { status: "already_saved", case_id: id, path: path }
        end
        if visible(existing).any? { |line| line[HEADING, 1] == id }
          raise ArgumentError, "IDの重複: #{id}"
        end

        separator = ""
        unless existing.empty? || existing.end_with?("\n\n")
          separator = existing.end_with?("\n") ? "\n" : "\n\n"
        end
        addition = separator + text
        addition += "\n#{marker(key, 'append')}\n" if key
        records(existing + addition)
        write_receipt(key, receipt) if key

        original_size = file.size
        file.seek(0, IO::SEEK_END)
        begin
          sync_content(file, addition)
        rescue SystemCallError, IOError
          file.truncate(original_size)
          raise
        end
      end

      { status: "appended", case_id: id, path: path }
    end

    def append_reply(data)
      key = turn_key(data)
      id = data.fetch("case_id")
      path = case_path(id)
      reply = data["reply"]
      raise ArgumentError, "replyは空でない1行が必要" unless reply.is_a?(String) && !reply.strip.empty? && !reply.match?(/[\\r\\n]/)

      line = "- 理解確認への返答: #{reply}"
      receipt = { "case_id" => id, "mode" => "reply", "reply_digest" => Digest::SHA256.hexdigest(line) }
      ensure_same_receipt(key, receipt)

      File.open(File.join(ROOT, path), File::RDWR, encoding: "UTF-8") do |file|
        file.flock(File::LOCK_EX) or raise IOError, "Learning Caseのロックに失敗"
        existing = file.read
        raise ArgumentError, "Caseが見つかりません: #{id}" unless records(existing).any? { |row| row["case_id"] == id }

        write_receipt(key, receipt)
        section = case_section(existing, id)
        index = section.index(marker(key, "reply"))
        if index
          raise ArgumentError, "このターンの返答が既存記録と異なります" unless section[index + 1] == line
          return { status: "already_saved", case_id: id, path: path }
        end

        # コード例の見出しを避け、対象Caseの末尾にだけ追記する。
        lines = visible_lines(existing)
        start = lines.index { |item, _| item[HEADING, 1] == id }
        following = lines.drop(start + 1).find { |item, _| HEADING.match?(item) }
        boundary = following ? existing.lines.first(following.last).join.length : existing.length
        updated = existing.dup.insert(boundary, "\n#{marker(key, 'reply')}\n#{line}\n\n")
        records(updated)
        begin
          file.rewind
          sync_content(file, updated)
        rescue SystemCallError, IOError
          file.rewind
          sync_content(file, existing)
          file.truncate(existing.bytesize)
          raise
        end
      end

      { status: "appended", case_id: id, path: path }
    end

  end
end

if $PROGRAM_NAME == __FILE__
  begin
    data = JSON.parse(STDIN.read)
    raise ArgumentError, "JSONオブジェクトが必要です" unless data.is_a?(Hash)

    learning_case = ProgrammingAI::LearningCase
    case ARGV
    when []
      puts learning_case.render(data)
    when ["--append"]
      puts JSON.generate(learning_case.with_turn_lock(data) { learning_case.append(data) })
    when ["--append-reply"]
      puts JSON.generate(learning_case.with_turn_lock(data) { learning_case.append_reply(data) })
    when ["--mark-out-of-scope"]
      puts JSON.generate(learning_case.with_turn_lock(data) { learning_case.mark_out_of_scope(data) })
    when ["--prompt-hook"]
      puts JSON.generate(learning_case.prompt_hook(data))
    when ["--stop-hook"]
      puts JSON.generate(learning_case.stop_hook(data))
    else
      raise ArgumentError, "unknown learning_case.rb mode"
    end
  rescue ArgumentError, JSON::ParserError, SystemCallError, IOError => error
    warn error.message
    exit 1
  end
end
