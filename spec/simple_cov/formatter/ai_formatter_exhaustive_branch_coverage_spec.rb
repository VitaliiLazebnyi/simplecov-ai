# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'fileutils'
require 'tmpdir'

# Measures the fixture's real coverage through the suite's own Coverage session and formats it.
# Under mutant no coverage session runs (see spec_helper.rb), so these examples are excluded
# there (`mutant: false`); the formatter's subjects are covered by the exact-report specs. On an
# engine that records no branch coverage the examples are skipped after the report is produced.
RSpec.describe(SimpleCov::Formatter::AIFormatter, mutant: false) do
  let(:fixture_path) { File.expand_path('../../fixtures/exhaustive_branching.rb', __dir__) }
  let(:report_path)  { 'coverage/exhaustive_test_ai_report.md'                             }
  # Every method with a missed arm or line, in source order. `&&`, `||` and their assignment
  # forms produce no branch data in Ruby's coverage, and neither does the one-line `in` pattern
  # since Ruby 3.4 compiles with Prism, so those methods have no deficit.
  let(:expected_headings) do
    headings = %w[
      ExhaustiveBranching.test_if_else
      ExhaustiveBranching.test_unless_else
      ExhaustiveBranching.test_ternary
      ExhaustiveBranching.test_case_when
      ExhaustiveBranching.test_safe_nav
      ExhaustiveBranching.test_while_loop
      ExhaustiveBranching.test_until_loop
      ExhaustiveBranching.test_pattern_matching
      ExhaustiveBranching.test_inline_if
      ExhaustiveBranching.test_multiple_when
      ExhaustiveBranching.test_chained_safe_nav
      ExhaustiveBranching.test_inline_rescue
      ExhaustiveBranching.test_begin_rescue
    ]
    next headings if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new('3.4')

    one_line_pattern = 'ExhaustiveBranching.test_one_line_pattern'
    headings.insert(headings.index('ExhaustiveBranching.test_chained_safe_nav'), one_line_pattern)
  end

  # Ruby 2.7 flags the fixture's pattern matching as experimental while it compiles the file
  # ("Pattern matching is experimental"), and Ruby 3.0 still flags its one-line `in` ("One-line
  # pattern matching is experimental"), so that notice is asserted as the fixture is first loaded
  # instead of being left to reach STDERR; Ruby 3.1 and later load it silently.
  def load_fixture
    return if defined?(ExhaustiveBranching)

    notice = Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.1') ? /[Pp]attern matching is experimental/ : ''
    expect { require_relative('../../fixtures/exhaustive_branching') }
      .to(output(notice).to_stderr)
  end

  before do
    load_fixture

    # Execute specific paths to ensure at least one missed branch per construct
    ExhaustiveBranching.test_if_else(true)
    ExhaustiveBranching.test_unless_else(true)
    ExhaustiveBranching.test_ternary(true)
    ExhaustiveBranching.test_case_when(1)
    ExhaustiveBranching.test_safe_nav(nil)
    ExhaustiveBranching.test_logical_and(true, true)
    ExhaustiveBranching.test_logical_or(true, true)
    ExhaustiveBranching.test_logical_or_assign(nil, true)
    ExhaustiveBranching.test_logical_and_assign(true, true)
    ExhaustiveBranching.test_while_loop(false)
    ExhaustiveBranching.test_until_loop(true)
    ExhaustiveBranching.test_pattern_matching(1)
    ExhaustiveBranching.test_begin_rescue(false)

    # New edge cases
    ExhaustiveBranching.test_inline_if(true)
    ExhaustiveBranching.test_multiple_when(1)

    # Justification: Deliberately swallowing exception to execute specific path.
    begin
      ExhaustiveBranching.test_one_line_pattern({ a: 1 })
    rescue NoMatchingPatternError => error
      # Intentionally swallowed to execute specific path
      error.class
    end
    ExhaustiveBranching.test_chained_safe_nav(nil)

    described_class.configure do |config|
      config.report_path = report_path
      config.output_to_console = false
    end
    capture_stdout { described_class.new.format(session_result(fixture_path)) }
  end

  after do
    described_class.reset_configuration!
    FileUtils.rm_f(report_path)
  end

  # The deficit lines the report must contain, in the order the fixture defines the constructs
  # (nodes are listed in source order, so the report must list these lines in this order too).
  def ordered_deficit_lines(*snippets)
    lines =
      snippets.map do |snippet|
        "^  - \\*\\*Branch Deficit:\\*\\* \\[L\\d+(?:-\\d+)?\\] #{Regexp.escape(snippet)}$"
      end
    Regexp.new(lines.join('.*'), Regexp::MULTILINE)
  end

  # Formatting proves that what this engine's Coverage recorded builds a Result and renders; the
  # examples below assert branch deficits, which only an engine recording branches produces.
  it 'writes the report from what this engine recorded' do
    expect(File.size?(report_path)).to(be_positive)
  end

  if SimpleCovFixtures.branch_coverage_measurable?
    it 'lists the standard control-flow deficits in source order under their methods' do
      pattern = ordered_deficit_lines(
        'Missing coverage for `else` branch: `:if_false`',
        'Missing coverage for `then` branch: `:unless_true`',
        'Missing coverage for `else` branch: `:ternary_false`',
        'Missing coverage for `when` branch: `:case_two`',
        'Missing coverage for `else` branch: `:case_else`',
        'Missing coverage for `then` branch: `obj&.name`'
      )
      expect(File.read(report_path, encoding: Encoding::UTF_8)).to(match(pattern))
    end

    it 'lists the loop and pattern-matching deficits in source order' do
      pattern = ordered_deficit_lines(
        'Missing coverage for `body` branch: `break :while_break`',
        'Missing coverage for `body` branch: `break :until_break`',
        'Missing coverage for `in` branch: `:pattern_two`',
        'Missing coverage for `else` branch: `:pattern_else`'
      )
      expect(File.read(report_path, encoding: Encoding::UTF_8)).to(match(pattern))
    end

    it 'lists the edge-case deficits in source order' do
      pattern = ordered_deficit_lines(
        'Missing coverage for `else` branch: `:inline_yes if cond`',
        'Missing coverage for `else` branch: `:multiple_when_else`',
        'Missing coverage for `then` branch: `obj&.a`',
        'Missing coverage for `then` branch: `obj&.a&.b`'
      )
      expect(File.read(report_path, encoding: Encoding::UTF_8)).to(match(pattern))
    end

    it 'attributes every deficit to a method of the fixture module, in source order' do
      headings = File.read(report_path, encoding: Encoding::UTF_8).scan(/^- `(ExhaustiveBranching\.\w+)`$/).flatten
      expect(headings).to(eq(expected_headings))
    end
  end
end
