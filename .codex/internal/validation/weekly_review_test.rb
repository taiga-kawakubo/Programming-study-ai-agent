# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require "rbconfig"
require_relative "../scripts/weekly_review"

class WeeklyReviewTest < Minitest::Test
  FORMAT = ProgrammingAI::WeeklyReview
  CHECKER = ProgrammingAI::WeeklyReviewOnPrompt
  NOW = Time.iso8601("2026-12-20T00:00:00Z")
  SCRIPT = File.expand_path("../scripts/weekly_review.rb", __dir__)

  def setup
    @root = Dir.mktmpdir("programmingai weekly review ")
    @path = File.join(@root, CHECKER::PROFILE)
    FileUtils.mkdir_p(File.dirname(@path))
    @header = "---\nweekly_review_start: 2026-12-07\n---\n\n# 学習者の週次記録\n\n"
    @empty_profile = @header + "現在、週次記録はまだない。\n"
    File.write(@path, @empty_profile)
    @writer = FORMAT.new(root: @root, now: NOW)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def data
    {
      "week_start" => "2026-12-07", "week_end" => "2026-12-12",
      "evidence" => "- [2026-12-08の記録](learning-cases/2026-12-08.md)\n- 記録なしの日もある",
      "progress" => "配列の走査を自力で説明した。",
      "difficulties" => "比較条件に迷った。",
      "assessment" => "条件の言語化をもう一度確認する。",
      "next_steps" => "境界値のテストを書く。",
      "corrections" => "なし"
    }
  end

  def profile
    File.read(@path)
  end

  def test_first_weekday_initializes_once_and_preserves_other_content
    fresh = @empty_profile.sub("2026-12-07", "unset")
    File.write(@path, fresh)
    wednesday = Time.iso8601("2026-12-09T09:00:00+09:00")
    output, error, status = Open3.capture3(
      { "PROGRAMMING_AI_PROJECT_ROOT" => @root, "PROGRAMMING_AI_WEEKLY_NOW" => wednesday.iso8601 },
      RbConfig.ruby, SCRIPT, "--initialize"
    )

    assert status.success?, error
    assert_equal "initialized", JSON.parse(output).fetch("status")
    assert_equal @empty_profile, profile
    assert_equal "already_initialized", @writer.initialize_start
    assert_equal @empty_profile, profile
  end

  def test_first_sunday_does_not_generate_a_review_of_the_previous_week
    File.write(@path, @empty_profile.sub("2026-12-07", "unset"))
    sunday = Time.iso8601("2026-12-13T08:00:00+09:00")
    writer = FORMAT.new(root: @root, now: sunday)

    assert_equal "initialized", writer.initialize_start
    assert_includes profile, "weekly_review_start: 2026-12-13"
    assert_empty CHECKER.new(root: @root, now: sunday).pending_weeks
    assert_equal [{ week_start: "2026-12-13", week_end: "2026-12-19", action: "analyze" }],
                 CHECKER.new(root: @root, now: sunday + 7 * 86_400).pending_weeks
  end

  def test_invalid_start_is_preserved
    bad = @empty_profile.sub("2026-12-07", "2026-12-08")
    File.write(@path, bad)

    assert_raises(ArgumentError) { @writer.initialize_start }
    assert_equal bad, profile
  end

  def test_render_preserves_existing_section_order_without_writing
    report = @writer.render(data)
    assert_equal [
      "## 2026-12-07 〜 2026-12-12",
      "### 根拠と対象",
      "### 前週の進歩",
      "### 繰り返したつまずき・確認したい点",
      "### 今週の見立て（仮説）",
      "### 次週の学習方法",
      "### 学習者の訂正"
    ], report.lines.grep(/^##/).map(&:chomp)
    assert_includes report, "作成日: 2026-12-20"
    assert_includes report, data["evidence"]
    assert report.end_with?("review_status: completed\nnotified_on: pending\n")
    assert_equal @empty_profile, profile
  end

  def test_save_is_idempotent_and_is_visible_to_hook
    assert_equal "saved", @writer.save(data)
    assert_equal @header + @writer.render(data), profile
    snapshot = profile
    assert_equal "already_saved", @writer.save(data.merge("progress" => "別の案"))
    assert_equal snapshot, profile
    assert_equal "notify", CHECKER.new(root: @root, now: NOW).pending_weeks.first.fetch(:action)

    assert_equal "notified", @writer.mark_notified("2026-12-07", "2026-12-12")
    assert_equal snapshot.sub("notified_on: pending", "notified_on: 2026-12-20"), profile
    refute CHECKER.new(root: @root, now: NOW).pending_weeks.any? { |row| row[:week_start] == "2026-12-07" }
    assert_equal "already_notified", @writer.mark_notified("2026-12-07", "2026-12-12")
  end

  def test_update_finishes_partial_review_and_keeps_corrections_and_adjacent_sections
    correction = "- 12月11日、理解度の記述を訂正した。"
    older = "## 2026-11-30 〜 2026-12-06\n\n過去のレビュー\nreview_status: completed\nnotified_on: 2026-12-08\n\n"
    partial = "## 2026-12-07 〜 2026-12-12\n\n下書き\n\n### 学習者の訂正\n#{correction}\n\nnotified_on: pending\n\n"
    following = "## 2026-12-13 〜 2026-12-19\n\n後続の記録\n"
    File.write(@path, @header + older + partial + following)

    assert_equal "saved", @writer.save(data)
    assert_equal @header + older + @writer.render(data.merge("corrections" => correction)) + "\n" + following, profile
  end

  def test_backfill_inserts_before_later_report
    later = data.merge("week_start" => "2026-12-13", "week_end" => "2026-12-19")
    assert_equal "saved", @writer.save(later)
    assert_equal "saved", @writer.save(data)
    assert_equal @header + @writer.render(data) + "\n" + @writer.render(later), profile
  end

  def test_invalid_fields_and_overlapping_periods_leave_profile_unchanged
    [
      { "evidence" => " " }, { "progress" => 7 }, { "week_start" => "2026-2-8" },
      { "week_end" => "2026-12-06" }, { "week_end" => "2026-12-20" },
      { "assessment" => "暫定\nnotified_on: 2026-12-19" }, { "progress" => "    ## 偽物" },
      { "next_steps" => "~~~ruby\nx = 1" }
    ].each do |changes|
      assert_raises(ArgumentError) { @writer.save(data.merge(changes)) }
      assert_equal @empty_profile, profile
    end

    @writer.save(data)
    snapshot = profile
    assert_raises(ArgumentError) { @writer.save(data.merge("week_end" => "2026-12-13")) }
    assert_equal snapshot, profile
  end

  def test_two_cli_processes_only_save_one_entry
    env = { "PROGRAMMING_AI_PROJECT_ROOT" => @root, "PROGRAMMING_AI_WEEKLY_NOW" => NOW.iso8601 }
    answers = 2.times.map do
      Thread.new do
        output, error, status = Open3.capture3(env, RbConfig.ruby, SCRIPT, "--save", stdin_data: JSON.generate(data))
        raise error unless status.success?
        JSON.parse(output).fetch("status")
      end
    end.map(&:value)
    assert_equal %w[already_saved saved], answers.sort
    assert_equal @header + @writer.render(data), profile
  end
end
