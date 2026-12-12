# frozen_string_literal: true

require "erb"
require "tempfile"
require_relative "weekly_review_on_prompt"

module ProgrammingAI
  class WeeklyReview
    TEMPLATE = File.expand_path("../../agents/mentor/skills/weekly-review/templates/weekly_review.md.erb", __dir__)
    FIELDS = %w[evidence progress difficulties assessment next_steps corrections].freeze
    COMPLETED = /^review_status: completed\r?$/
    NOTIFIED = /^notified_on: ([^\r\n]+)\r?$/
    CORRECTIONS = /^### 学習者の訂正\r?\n(.*?)(?=^### |^review_status:|^notified_on:|\z)/m
    EMPTY_PROFILE_MESSAGE = /^現在、週次記録はまだない。\r?\n?/

    def initialize(root:, now:)
      @path = File.join(File.expand_path(root), WeeklyReviewOnPrompt::PROFILE)
      @today = now.getlocal(WeeklyReviewOnPrompt::JAPAN_OFFSET).to_date
    end

    def initialize_start
      with_profile do |profile|
        value = profile[WeeklyReviewOnPrompt::START_PATTERN, 1]
        if value != "unset"
          WeeklyReviewOnPrompt.start_date(value)
          next ["already_initialized", nil]
        end

        # 日曜の学習は新しい週に属する。以前の月曜の開始日は維持する。
        start_date = @today.sunday? ? @today : @today - (@today.cwday - 1)
        updated = profile.sub(WeeklyReviewOnPrompt::START_PATTERN) do |line|
          line.sub("unset", start_date.to_s)
        end
        ["initialized", updated]
      end
    end

    def render(data)
      review, = prepare(data)
      render_review(review)
    end

    def save(data)
      review, period = prepare(data)

      with_profile do |profile|
        existing, matches = lookup(profile, period)
        next ["already_saved", nil] if existing && completed?(existing)

        if existing
          preserve_corrections(review, existing)
          profile[existing.begin(0)...existing.end(0)] = render_review(review) + (existing.end(0) < profile.length ? "\n" : "")
        else
          profile.sub!(EMPTY_PROFILE_MESSAGE, "") if matches.empty?
          following = matches.find { |section| section[1] > review.fetch("week_end") }
          insertion = following ? following.begin(0) : profile.length
          before = profile[0...insertion]
          after = profile[insertion..]
          unless before.empty? || before.match?(/\r?\n\r?\n\z/)
            before += before.end_with?("\n") ? "\n" : "\n\n"
          end
          profile = before + render_review(review)
          profile << "\n" << after unless after.empty?
        end

        ["saved", profile]
      end
    end

    def mark_notified(from, to)
      period = date_period(from, to)

      with_profile do |profile|
        existing, = lookup(profile, period)
        raise ArgumentError, "通知対象の完了済みレビューがありません" unless existing && completed?(existing)

        date = notification_date(existing[3][NOTIFIED, 1])
        next ["already_notified", nil] if date && date > period.last && date <= @today

        existing_text = existing[0]
        notification = "notified_on: #{@today}"
        if existing_text.match?(NOTIFIED)
          existing_text = existing_text.sub(NOTIFIED) do |line|
            line.end_with?("\r") ? notification + "\r" : notification
          end
        else
          newline = existing_text.include?("\r\n") ? "\r\n" : "\n"
          existing_text = existing_text.rstrip + newline + notification + newline
          existing_text << newline if existing.end(0) < profile.length
        end
        profile[existing.begin(0)...existing.end(0)] = existing_text
        ["notified", profile]
      end
    end

    private

    def notification_date(value)
      Date.iso8601(value) if value && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    rescue Date::Error
      nil
    end

    def prepare(data)
      raise ArgumentError, "JSONオブジェクトを指定してください" unless data.is_a?(Hash)

      from, to = data.values_at("week_start", "week_end")
      period = date_period(from, to)
      review = { "week_start" => from, "week_end" => to }
      FIELDS.each do |key|
        value = data[key]
        raise ArgumentError, "#{key}には空でない文字列が必要です" unless value.is_a?(String) && !value.strip.empty?

        review[key] = value.strip
        validate_section(review[key], key)
      end
      [review, period]
    end

    def date_period(from, to)
      dates = [from, to].map do |value|
        unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
          raise ArgumentError, "集計期間はYYYY-MM-DDで指定してください"
        end

        Date.iso8601(value)
      end
      start, finish = dates
      unless (0..6).cover?(finish - start) && finish < @today
        raise ArgumentError, "終了済みの1〜7日間を指定してください"
      end

      dates
    end

    def validate_section(value, key)
      fence = nil
      value.each_line do |line|
        if line.match?(/^ {0,3}[#]{1,3}(?:[ \t]|$)|^(?:review_status|notified_on|作成日):/)
          raise ArgumentError, "#{key}の中に見出しまたは管理項目があります"
        end

        if fence
          fence = nil if line.match?(/\A {0,3}#{Regexp.escape(fence[0])}{#{fence.length},}[ \t]*\r?\n?\z/)
        else
          fence = line[/\A {0,3}(`{3,}|~{3,})/, 1]
        end
      end
      raise ArgumentError, "#{key}のコードブロックが閉じていません" if fence
    end

    def render_review(review)
      created_on = @today.to_s
      ERB.new(File.read(TEMPLATE, encoding: "UTF-8")).result(binding)
    end

    def lookup(profile, period)
      matches = profile.to_enum(:scan, WeeklyReviewOnPrompt::SECTION_PATTERN).map { Regexp.last_match }
      matching = matches.select do |section|
        [section[1], section[2]] == period.map(&:iso8601)
      end
      raise ArgumentError, "対象期間の見出しが重複しています" if matching.size > 1

      matches.each do |section|
        next if section == matching.first
        next if section[1] > period.last.iso8601 || section[2] < period.first.iso8601

        raise ArgumentError, "既存レビュー（#{section[1]} 〜 #{section[2]}）と対象期間が重なります"
      end
      [matching.first, matches]
    end

    def completed?(section)
      section[3].match?(COMPLETED)
    end

    def preserve_corrections(review, existing)
      prior = existing[3][CORRECTIONS, 1]&.strip
      return if !prior || prior.empty? || prior == "なし" || prior == "なし。" || review.fetch("corrections").include?(prior)

      current = review.fetch("corrections")
      review["corrections"] = %w[なし なし。].include?(current) ? prior : "#{prior}\n\n#{current}"
      validate_section(review.fetch("corrections"), "corrections")
    end

    def with_profile
      directory = File.dirname(@path)
      # ディレクトリをロックすることで、ファイルを置き換えた後も同じロックを使う。
      File.open(directory, "r") do |lock|
        raise IOError, "週次履歴をロックできません" unless lock.flock(File::LOCK_EX)

        profile = File.read(@path, encoding: "UTF-8")
        status, updated = yield(profile)
        if updated
          Tempfile.create([".weekly-review-", ".md"], directory, encoding: "UTF-8") do |file|
            file.chmod(File.stat(@path).mode & 0o777)
            file.write(updated)
            file.flush
            file.fsync
            file.close
            File.rename(file.path, @path)
          end
        end
        status
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    root = ENV.fetch("PROGRAMMING_AI_PROJECT_ROOT", File.expand_path("../../..", __dir__))
    writer = ProgrammingAI::WeeklyReview.new(root: root, now: ProgrammingAI::WeeklyReviewOnPrompt.now)
    case ARGV
    when []
      puts writer.render(JSON.parse(STDIN.read))
    when ["--initialize"]
      puts JSON.generate(status: writer.initialize_start)
    when ["--save"]
      puts JSON.generate(status: writer.save(JSON.parse(STDIN.read)))
    else
      if ARGV.length == 3 && ARGV.first == "--mark-notified"
        puts JSON.generate(status: writer.mark_notified(*ARGV.drop(1)))
      else
        abort "使い方: ruby #{File.basename(__FILE__)} [--initialize | --save | --mark-notified 開始日 終了日]"
      end
    end
  rescue ArgumentError, JSON::ParserError, SystemCallError, IOError => error
    abort "週次レビューの処理に失敗しました: #{error.message}"
  end
end
