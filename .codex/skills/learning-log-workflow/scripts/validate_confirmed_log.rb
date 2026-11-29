#!/usr/bin/env ruby
# frozen_string_literal: true

path = ARGV.first

abort "使い方: ruby #{__FILE__} learning-logs/YYYY-MM-DD-NNN-日本語件名.md" if path.nil? || path.empty?
abort "ファイルが見つかりません: #{path}" unless File.file?(path)

header = File.readlines(path, chomp: true).first(40)

rules = {
  'case_id' => /^case_id:\s+\d{4}-\d{2}-\d{2}-\d{3}\s*$/,
  'status' => /^status:\s+(?:in_progress|completed)\s*$/,
  'main_topic' => /^main_topic:\s+\S.*$/,
  'related_terms' => /^related_terms:\s+\S.*$/,
  'next_action' => /^next_action:\s+\S.*$/,
}

errors = rules.each_with_object([]) do |(field, pattern), result|
  next if header.any? { |line| line.match?(pattern) }

  result << "#{field}がない、空、または形式が不正です"
end

unless errors.empty?
  warn "確定学習ログの検証に失敗しました: #{path}"
  errors.each { |error| warn "- #{error}" }
  exit 1
end

puts "確定学習ログの管理情報を確認しました: #{path}"
