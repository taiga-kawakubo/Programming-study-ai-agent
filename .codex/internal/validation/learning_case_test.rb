# frozen_string_literal: true
require "minitest/autorun"
require_relative "ProgrammingAIAgent"

class LearningCaseTest < Minitest::Test
  Case = ProgrammingAI::LearningCase
  def data(n = 1)
    Case::BODY.product(["未確認"]).to_h.merge(
      "case_id" => format("2026-12-11-%03d", n), "title" => "配列",
      "classification" => "unit", "main_topic" => "JS", "related_terms" => "filter",
      "質問内容" => "何が返る？", "回答結果" => "未回答")
  end

  def test_repeated_questions
    text = +"## 2026-12-11-000 旧記録\nstatus: completed\n"
    100.times { |i| text << Case.render(data(i + 1)) }
    assert_equal (1..100).map { |i| data(i)["case_id"] }, Case.records(text).map { |r| r["case_id"] }
    refute_includes Case.render(data), "status:"
  end

  def test_examples_are_not_metadata
    ["~~~", "```"].each do |f|
      text = Case.render(data.merge("質問内容" => "#{f}md\n#{Case.render(data(2))}#{f}\nclassification: error\ncase_id: example"))
      assert_equal ["unit"], Case.records(text).map { |r| r["classification"] }
    end
  end

  def test_invalid_fields
    ["unit/assess","unit（補足）","", "unit\nstatus: completed"].each do |v|
      assert_raises(ArgumentError) { Case.render(data.merge("classification" => v)) }
    end
    text = Case.render(data)
    assert_raises(ArgumentError) { Case.records(text + text) }
    assert_raises(ArgumentError) { Case.records(text.sub(Case::STOP, "")) }
    assert_raises(ArgumentError) { Case.records(text.sub(Case::STOP, "classification: unit\n#{Case::STOP}")) }
    assert_raises(ArgumentError) { Case.records(text.sub("-001", "-002")) }
    assert_raises(ArgumentError) { Case.render(data.merge("質問内容" => " ")) }
  end
end
