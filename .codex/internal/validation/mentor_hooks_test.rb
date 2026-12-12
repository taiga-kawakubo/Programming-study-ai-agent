# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require_relative "../scripts/daily_rollup_on_prompt"
require_relative "../scripts/weekly_review_on_prompt"
require_relative "../scripts/soul_on_prompt"

class MentorHooksTest < Minitest::Test
  PROJECT_ROOT = File.expand_path("../../..", __dir__)

  def setup
    @root = Dir.mktmpdir("programmingai mentor test ")
    profile
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def write(path, body)
    absolute = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(absolute))
    File.write(absolute, body)
  end

  def snapshot
    Dir.glob(File.join(@root, "**", "*"), File::FNM_DOTMATCH).select { |p| File.file?(p) }
       .map { |p| [p.delete_prefix(@root), File.binread(p)] }.to_h
  end

  def profile(start: "2026-09-28", entries: "")
    write(ProgrammingAI::WeeklyReviewOnPrompt::PROFILE, "---\nweekly_review_start: #{start}\n---\n# 週次記録\n#{entries}")
  end

  def entry(from: "2026-09-28", to: "2026-10-04", completed: true, notified: "pending")
    "## #{from} 〜 #{to}\n\n### 根拠\n記録への参照\n### 助言\n確認手順を試す\n" +
      (completed ? "review_status: completed\n" : "") + "notified_on: #{notified}\n"
  end

  def daily(date = "2026-10-02")
    ProgrammingAI::DailyRollupOnPrompt.new(root: @root, today: Date.iso8601(date))
  end

  def weekly(date = "2026-10-05")
    ProgrammingAI::WeeklyReviewOnPrompt.new(root: @root, today: Date.iso8601(date))
  end

  def test_daily_requests_briefing_without_creating_files
    before = snapshot
    work = daily.pending_work
    assert_equal "create", work[:briefing_action]
    assert_nil work[:daily_profile]
    assert_equal before, snapshot
  end

  def test_daily_requests_previous_profile_only_when_source_exists
    write("learning-cases/2026-10-01.md", "一次記録")
    assert_equal "notebook/daily-learning-profiles/2026-10-01.md", daily.pending_work[:daily_profile]
    write("notebook/daily-learning-profiles/2026-10-01.md", "既存要約")
    assert_nil daily.pending_work[:daily_profile]
  end

  def test_legacy_briefing_requests_skill_without_overwriting
    write("notebook/mentor-briefings/2026-10-02.md", "# 旧メモ\n回答履歴")
    before = snapshot
    assert_equal "create", daily.pending_work[:briefing_action]
    capture_io { daily.run }
    assert_equal before, snapshot
  end

  def test_saved_but_not_displayed_briefing_remains_pending
    write("notebook/mentor-briefings/2026-10-02.md", "briefing_status: ready\ndisplayed_on: pending\n")
    assert_equal "display", daily.pending_work[:briefing_action]
    assert_equal "display", daily.pending_work[:briefing_action]
  end

  def test_displayed_briefing_is_quiet_but_next_day_is_pending
    write("notebook/mentor-briefings/2026-10-02.md", "briefing_status: ready\ndisplayed_on: 2026-10-02\n")
    assert_nil daily.pending_work
    assert_equal "create", daily("2026-10-03").pending_work[:briefing_action]
  end

  def test_missing_profile_can_be_finished_without_displaying_again
    write("learning-cases/2026-10-01.md", "一次記録")
    write("notebook/mentor-briefings/2026-10-02.md", "briefing_status: ready\ndisplayed_on: 2026-10-02\n")
    assert_nil daily.pending_work[:briefing_action]
    refute_nil daily.pending_work[:daily_profile]
  end

  def test_week_is_not_due_until_monday
    assert_empty weekly("2026-10-02").pending_weeks
    assert_empty weekly("2026-10-04").pending_weeks
    assert_equal [{ week_start: "2026-09-28", week_end: "2026-10-04", action: "analyze" }], weekly.pending_weeks
  end

  def test_unset_start_requests_initialization_without_writing
    profile(start: "unset")
    before = snapshot
    assert_equal [{ week_start: "2026-09-28", week_end: "2026-10-04", action: "initialize" }], weekly("2026-10-04").pending_weeks
    output, error = capture_io { weekly("2026-10-04").run }
    context = JSON.parse(output).fetch("hookSpecificOutput").fetch("additionalContext")
    assert_includes context, "initialize"
    assert_includes context, "weekly-review/SKILL.md"
    assert_empty error
    assert_equal before, snapshot
  end

  def test_deferred_initialization_uses_week_of_actual_start
    profile(start: "unset")
    before = snapshot
    assert_equal "2026-09-28", weekly("2026-10-04").pending_weeks.first[:week_start]
    assert_equal "2026-10-12", weekly("2026-10-14").pending_weeks.first[:week_start]
    assert_equal before, snapshot

    # main Agentが初回の学習入力で開始週だけ保存した状態。
    profile(start: "2026-10-12")
    assert_empty weekly("2026-10-18").pending_weeks
    assert_equal [{ week_start: "2026-10-12", week_end: "2026-10-18", action: "analyze" }], weekly("2026-10-19").pending_weeks
  end

  def test_missed_monday_is_processed_on_next_visit
    assert_equal weekly.pending_weeks, weekly("2026-10-08").pending_weeks
  end

  def test_multiple_missing_weeks_are_separate_and_chronological
    weeks = weekly("2026-10-20").pending_weeks
    assert_equal %w[2026-09-28 2026-10-05 2026-10-12], weeks.map { |w| w[:week_start] }
    assert_equal %w[2026-10-04 2026-10-11 2026-10-18], weeks.map { |w| w[:week_end] }
  end

  def test_incomplete_entry_is_not_completed
    profile(entries: entry(completed: false))
    assert_equal "analyze", weekly.pending_weeks.first[:action]
  end

  def test_completed_entry_only_needs_notification
    profile(entries: entry)
    assert_equal "notify", weekly.pending_weeks.first[:action]
    before = snapshot
    capture_io { weekly.run }
    assert_equal before, snapshot
  end

  def test_notified_week_is_not_repeated
    profile(entries: entry(notified: "2026-10-05"))
    assert_empty weekly.pending_weeks
    assert_equal ["2026-10-05"], weekly("2026-10-12").pending_weeks.map { |w| w[:week_start] }
  end

  def test_wrong_period_does_not_suppress_due_week
    profile(entries: entry(to: "2026-10-03", notified: "2026-10-05"))
    assert_equal "analyze", weekly.pending_weeks.first[:action]
  end

  def test_future_or_preclose_notification_is_pending
    ["2026-10-06", "2026-10-04"].each do |value|
      profile(entries: entry(notified: value))
      assert_equal "notify", weekly.pending_weeks.first[:action]
    end
  end

  def test_year_and_leap_day_boundaries
    profile(start: "2026-12-28")
    assert_equal "2027-01-03", weekly("2027-01-04").pending_weeks.first[:week_end]
    profile(start: "2028-02-28")
    assert_equal "2028-03-05", weekly("2028-03-06").pending_weeks.first[:week_end]
  end

  def test_invalid_notification_date_remains_pending
    profile(entries: entry(notified: "2026-10-32"))
    assert_equal "notify", weekly("2026-11-02").pending_weeks.first[:action]
  end

  def test_start_week_does_not_backfill_earlier_history
    profile(start: "2026-10-05")
    assert_empty weekly("2026-10-05").pending_weeks
    assert_equal ["2026-10-05"], weekly("2026-10-12").pending_weeks.map { |w| w[:week_start] }
  end

  def test_japan_time_boundary_and_explicit_test_date
    [ProgrammingAI::DailyRollupOnPrompt, ProgrammingAI::WeeklyReviewOnPrompt].each do |klass|
      assert_equal Date.new(2026, 10, 4), klass.today({}, Time.utc(2026, 10, 4, 14, 59))
      assert_equal Date.new(2026, 10, 5), klass.today({}, Time.utc(2026, 10, 4, 15, 0))
      assert_equal Date.new(2026, 10, 2), klass.today({ "PROGRAMMING_AI_TODAY" => "2026-10-02" }, Time.utc(2000))
    end
  end

  def test_bad_start_is_reported_without_consuming_work
    ["2026-09-29", "", "unknown", "2026-10-32"].each do |value|
      profile(start: value)
      before = snapshot
      output, error = capture_io { weekly.run }
      assert_empty output
      assert_includes error, "weekly check skipped"
      assert_equal before, snapshot
    end
  end

  def test_actual_hook_commands_work_together_in_isolated_project
    write("learning-cases/2026-10-04.md", "## 2026-10-04-001 Route\ncase_id: 2026-10-04-001\nmain_topic: Laravel\nrelated_terms: Route\n")
    write(".codex/agents/mentor/soul.md", "設計ヒント: 少ない\n実装ヒント: 普通\n図解: 普通\n説明の詳しさ: 普通\n")
    original = File.read(File.join(@root, "learning-cases/2026-10-04.md"))
    config = JSON.parse(File.read(File.join(PROJECT_ROOT, ".codex/hooks.json")))
    handlers = config.fetch("hooks").fetch("UserPromptSubmit").flat_map { |group| group.fetch("hooks") }
    assert_equal 3, handlers.size
    FileUtils.mkdir_p(File.join(@root, ".codex/internal"))
    FileUtils.cp_r(File.join(PROJECT_ROOT, ".codex/internal/scripts"), File.join(@root, ".codex/internal"))
    nested = File.join(@root, "作業フォルダ with spaces", "子フォルダ")
    FileUtils.mkdir_p(nested)
    refute File.exist?(File.join(@root, ".git"))

    # Gitが使えない環境を作り、保存先の上書き指定も使わずに接続を確認する。
    bin = File.join(@root, "test-bin")
    FileUtils.mkdir_p(bin)
    FileUtils.ln_s(RbConfig.ruby, File.join(bin, "ruby"))
    # macOSのRuby自体が起動時に使うunameも用意する。GitはPATHに含めない。
    %w[dirname uname].each do |name|
      executable = ENV.fetch("PATH").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, name) }
                      .find { |file| File.file?(file) && File.executable?(file) }
      refute_nil executable
      FileUtils.ln_s(executable, File.join(bin, name))
    end
    env = { "PATH" => bin, "PROGRAMMING_AI_PROJECT_ROOT" => nil, "PROGRAMMING_AI_TODAY" => "2026-10-05" }
    git_output, = Open3.capture3(env, "/bin/sh", "-c", "command -v git", chdir: nested)
    assert_empty git_output

    # 登録順に依存せず、日次・週次は同じ候補を返す。
    before = snapshot
    [@root, nested].each do |directory|
      handlers.reverse_each do |handler|
        output, error, status = Open3.capture3(env, handler.fetch("command"), chdir: directory)
        assert status.success?, error
        assert_empty error
        payload = JSON.parse(output).fetch("hookSpecificOutput")
        assert_equal "UserPromptSubmit", payload.fetch("hookEventName")
        context = payload.fetch("additionalContext")
        case handler.fetch("command")
        when /soul_on_prompt/
          assert_includes context, "設計ヒント: 少ない\n実装ヒント: 普通"
        when /daily_rollup_on_prompt/
          label, state = context.split(": ", 2)
          assert_equal "ProgrammingAI 日次候補", label
          assert_equal({ "date" => "2026-10-05",
                         "daily_profile" => "notebook/daily-learning-profiles/2026-10-04.md",
                         "briefing" => "notebook/mentor-briefings/2026-10-05.md",
                         "briefing_action" => "create" }, JSON.parse(state))
        else
          assert_includes context, "SKILL.md"
        end
      end
    end
    assert_equal before, snapshot
    assert_equal original, File.read(File.join(@root, "learning-cases/2026-10-04.md"))
    refute File.exist?(File.join(@root, "notebook/mentor-briefings/2026-10-05.md"))
    assert_equal "analyze", weekly.pending_weeks.first[:action]
  end

  def soul_context
    output, error = capture_io { ProgrammingAI::SoulOnPrompt.new(root: @root).run }
    assert_empty error
    JSON.parse(output).fetch("hookSpecificOutput").fetch("additionalContext")
  end

  def test_soul_reads_full_latest_text_without_writes
    body = "ヒント: 少ない\n意味: \"引用\"と\\記号\n今回だけの指定を優先する\n"
    write(".codex/agents/mentor/soul.md", body)
    before = snapshot
    assert_includes soul_context, body
    assert_equal before, snapshot
    write(".codex/agents/mentor/soul.md", "ヒント: 多い\n")
    assert_includes soul_context, "ヒント: 多い"
    assert_includes soul_context, "今回の学習者の明示指定を優先"
  end

  def test_soul_missing_and_invalid_encoding_do_not_write
    before = snapshot
    assert_includes soul_context, "読み込めませんでした"
    assert_equal before, snapshot
    write(".codex/agents/mentor/soul.md", "\xFF".b)
    before = snapshot
    assert_includes soul_context, "普通"
    assert_equal before, snapshot
  end

  def test_soul_passes_invalid_settings_to_main_agent
    body = "ヒント: 不正値\nヒント: 多い\n"
    write(".codex/agents/mentor/soul.md", body)
    before = snapshot
    assert_includes soul_context, body
    assert_equal before, snapshot
  end

  def test_hook_commands_skip_folder_without_project
    config = JSON.parse(File.read(File.join(PROJECT_ROOT, ".codex/hooks.json")))
    handlers = config.fetch("hooks").fetch("UserPromptSubmit").flat_map { |group| group.fetch("hooks") }
    before = snapshot
    handlers.each do |handler|
      output, error, status = Open3.capture3(handler.fetch("command"), chdir: @root)
      assert status.success?, error
      assert_empty output
      assert_empty error
    end
    assert_equal before, snapshot
  end
end
