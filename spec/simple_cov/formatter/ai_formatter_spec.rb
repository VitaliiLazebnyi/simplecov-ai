# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'fileutils'
require 'pathname'
require 'tmpdir'

# Whole-report expectations: the strongest oracle for every subject of the gem under mutant
# (see spec/support/mutant_scopes.rb).
RSpec.describe(SimpleCov::Formatter::AIFormatter, mutant_expression: MutantScopes.spec_levels) do
  let(:tmpdir)      { Dir.mktmpdir('scai')                         }
  let(:report_path) { File.join(tmpdir, 'report.md')               }
  let(:config)      { described_class.configuration                }
  let(:calc_path)   { write_source(tmpdir, 'calc.rb', calc_source) }
  let(:calc_result) { result_for(calc_path => calc_coverage)       }

  before do
    described_class.reset_configuration!
    described_class.configure { |configuration| configuration.report_path = report_path }
    # Reports name files relative to SimpleCov.root; pointing the root at the temp directory
    # keeps the expected documents free of machine-specific paths.
    allow(SimpleCov).to(receive(:root).and_return(tmpdir))
    freeze_time
  end

  after do
    described_class.reset_configuration!
    FileUtils.remove_entry(tmpdir)
  end

  # One covered method with a missed ternary arm and one never-invoked method whose body
  # repeats a statement, so branch, line and occurrence rendering all show up.
  def calc_source
    <<~RUBY
      module Sample
        class Calc
          def sign(number)
            number.positive? ? :pos : :neg
          end

          def never_called
            @never = 1
            @never = 1
          end
        end
      end
    RUBY
  end

  def calc_coverage
    {
      'lines' => line_hits(12, covered: [1, 2, 3, 4, 7], missed: [8, 9]),
      'branches' => {
        branch_descriptor(calc_source, :if, 0, 4, 'number.positive? ? :pos : :neg') => {
          branch_descriptor(calc_source, :then, 1, 4, ':pos') => 1,
          branch_descriptor(calc_source, :else, 2, 4, ':neg') => 0
        }
      }
    }
  end

  def perfect_lines
    line_hits(12, covered: [1, 2, 3, 4, 7, 8, 9])
  end

  def expected_calc_digest
    expected_header('FAILED', '71.4%', '50.0%') + <<~MARKDOWN
      ## Coverage Deficits

      ### `calc.rb`
      - `Sample::Calc#sign`
        - **Branch Deficit:** [L4] Missing coverage for `else` branch: `:neg`
      - `Sample::Calc#never_called`
        - **Line Deficit:** [L8] `@never = 1` (Occurrence 1 of 2).
        - **Line Deficit:** [L9] `@never = 1` (Occurrence 2 of 2).

    MARKDOWN
  end

  def formatter
    described_class.new
  end

  def format_and_read(result)
    capture_stdout { formatter.format(result) }
    File.read(report_path, encoding: Encoding::UTF_8)
  end

  # Runs the block with both standard streams captured; returns what each received. The originals are saved
  # before the `begin`, so the `ensure` always restores streams that were actually saved.
  def capture_streams
    original_streams = [$stdout, $stderr]
    begin
      $stdout = StringIO.new
      $stderr = StringIO.new
      yield
      [$stdout.string, $stderr.string]
    ensure
      $stdout, $stderr = original_streams
    end
  end

  describe '.configure' do
    it 'yields the process-global configuration' do
      described_class.configure { |configuration| configuration.max_file_size_kb = 10 }
      expect(config.max_file_size_kb).to(eq(10))
    end

    it 'does nothing if no block is given' do
      expect { described_class.configure }
        .not_to(raise_error)
    end
  end

  describe '#format' do
    it 'writes the digest to the configured path and announces the path on STDOUT' do
      announcement = capture_stdout { formatter.format(calc_result) }
      expect([announcement, File.read(report_path, encoding: Encoding::UTF_8)])
        .to(eq(["AI coverage digest written to #{report_path}\n", expected_calc_digest]))
    end

    it 'renders the header, then each deficit file with its nodes and exact snippets in source order' do
      expect(format_and_read(calc_result)).to(eq(expected_calc_digest))
    end

    it 'stamps the header with the current time as an ISO 8601 timestamp in the local offset' do
      expect(format_and_read(calc_result).lines[4])
        .to(eq("**Generated At:** #{ReportExpectations::FROZEN_ISO8601} (Local Timezone)\n"))
    end

    it 'keeps the sub-line branch snippet when the result was rebuilt from the JSON resultset' do
      expect(format_and_read(merged_result(calc_result))).to(eq(expected_calc_digest))
    end

    it 'echoes the whole digest instead of the announcement when output_to_console is on' do
      config.output_to_console = true
      printed = capture_stdout { formatter.format(calc_result) }
      expect(
        [
          printed,
          File.read(report_path, encoding: Encoding::UTF_8)
        ]
      ).to(eq([expected_calc_digest, expected_calc_digest]))
    end

    it 'summarises each node with coarse granularity' do
      config.granularity = :coarse
      expect(format_and_read(calc_result)).to(eq(expected_header('FAILED', '71.4%', '50.0%') + <<~MARKDOWN))
        ## Coverage Deficits

        ### `calc.rb`
        - `Sample::Calc#sign`
          - **Deficit:** Contains unexecuted lines or branches.
        - `Sample::Calc#never_called`
          - **Deficit:** Contains unexecuted lines or branches.

      MARKDOWN
    end

    it 'truncates over-long snippets at the configured line budget' do
      config.max_snippet_lines = 1
      long_path = write_source(tmpdir, 'wide.rb', "def wide\n  #{'a' * 100}\nend\n")
      digest = format_and_read(result_for(long_path => { 'lines' => [1, 0, nil] }))
      expect(digest).to(eq(expected_header('FAILED', '50.0%', '100.0%') + <<~MARKDOWN))
        ## Coverage Deficits

        ### `wide.rb`
        - `Object#wide`
          - **Line Deficit:** [L2] `#{'a' * 80}...`

      MARKDOWN
    end

    context 'with a fully covered result' do
      let(:covered_result) do
        branches = calc_coverage['branches'].transform_values { |arms| arms.transform_values { 1 } }
        result_for(calc_path => { 'lines' => perfect_lines, 'branches' => branches })
      end

      it 'reports PASSED and nothing but the header' do
        expect(format_and_read(covered_result)).to(eq(expected_header('PASSED', '100.0%', '100.0%')))
      end
    end

    context 'when branch coverage is not enabled for the run' do
      before { allow(SimpleCov).to(receive(:branch_coverage?).and_return(false)) }

      it 'reports N/A and judges the status by line coverage alone' do
        digest = format_and_read(result_for(calc_path => { 'lines' => perfect_lines }))
        expect(digest).to(eq(expected_header('PASSED', '100.0%', 'N/A (branch coverage not enabled)')))
      end
    end

    it 'reports 100.0% branch coverage when the run recorded no branches at all' do
      digest = format_and_read(result_for(calc_path => { 'lines' => perfect_lines }))
      expect(digest).to(eq(expected_header('PASSED', '100.0%', '100.0%')))
    end

    context 'when a deficit file is not valid Ruby' do
      let(:broken_path) { write_source(tmpdir, 'broken.rb', "class Broken\n  def half\n    1 +\n  end\n") }

      it 'degrades that file to raw line numbers under a parse-failure notice' do
        digest = format_and_read(result_for(broken_path => { 'lines' => [1, 1, 0, nil] }))
        expect(digest).to(eq(expected_header('FAILED', '66.6%', '100.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `broken.rb`
            - **ERROR:** AST Parsing Failed. Showing raw line numbers instead.
            - **Line Deficit:** [L3] `1 +`

        MARKDOWN
      end
    end

    # A left-nested chain of thousands of operators overflows the recursion of Prism's translation
    # layer: a real stack overflow (SystemStackError, or the Java error on JRuby), which is an
    # Exception, not a StandardError. The `parser` gem's own grammars do not recurse and parse
    # it, and so the file is resolved like any other.
    context 'when a deficit file nests an expression deeper than the stack allows' do
      let(:deep_source) { "def deep\n  #{Array.new(20_000, '1').join(' + ')}\nend\n\ndef missed\n  :missed\nend\n" }
      let(:deep_path)   { write_source(tmpdir, 'deep.rb', deep_source)                                             }

      # Asked of the selected grammar instead of parsing the chain a second time: TruffleRuby
      # does not always survive that overflow.
      def backend_parses?
        !described_class::ASTResolver::ParserBackend::GRAMMAR.name.start_with?('Prism::')
      end

      def expected_entry
        return "- `Object#missed`\n" if backend_parses?

        "  - **ERROR:** AST Parsing Failed. Showing raw line numbers instead.\n"
      end

      it 'resolves that file, or degrades it to raw line numbers where the parser backend overflows' do
        digest = format_and_read(result_for(deep_path => { 'lines' => [1, 1, nil, nil, 1, 0, nil] }))
        expect(digest).to(eq(expected_header('FAILED', '75.0%', '100.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `deep.rb`
          #{expected_entry.chomp}
            - **Line Deficit:** [L6] `:missed`

        MARKDOWN
      end
    end

    context 'with a branch SimpleCov recorded beyond the end of the file (a file that shrank)' do
      let(:stale_result) do
        stale_arm = { multiline_branch_descriptor(:then, 1, 99, 100) => 0 }
        branches = { multiline_branch_descriptor(:if, 0, 99, 100) => stale_arm }
        result_for(calc_path => { 'lines' => calc_coverage['lines'], 'branches' => branches })
      end

      it 'labels the deficit by its line range instead of a node, after the nodes it does resolve' do
        expect(format_and_read(stale_result)).to(eq(expected_header('FAILED', '71.4%', '0.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `calc.rb`
          - `Sample::Calc#never_called`
            - **Line Deficit:** [L8] `@never = 1` (Occurrence 1 of 2).
            - **Line Deficit:** [L9] `@never = 1` (Occurrence 2 of 2).
          - `Lines 99-100`
            - **Branch Deficit:** [L99-100] Missing coverage for `then` branch: ` `

        MARKDOWN
      end
    end

    context 'when the source cannot be read while snippets are rendered' do
      before do
        unreadable = calc_result.files.first
        [unreadable.missed_lines, unreadable.missed_branches, unreadable.skipped_lines]
        allow(unreadable).to(receive(:src).and_raise(Errno::EACCES))
      end

      it 'lists the deficits without snippets rather than raising' do
        expect(format_and_read(calc_result)).to(eq(expected_header('FAILED', '71.4%', '50.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `calc.rb`
          - `Sample::Calc#sign`
            - **Branch Deficit:** [L4] Missing coverage for `else` branch: ` `
          - `Sample::Calc#never_called`
            - **Line Deficit:** [L8] ` `
            - **Line Deficit:** [L9] ` `

        MARKDOWN
      end
    end

    context 'with a bypassed method' do
      let(:legacy_path) { write_source(tmpdir, 'legacy.rb', legacy_source) }
      let(:legacy_result) do
        result_for(legacy_path => { 'lines' => line_hits(11, covered: [1, 8], missed: [3, 4, 9]) })
      end

      def legacy_source
        <<~RUBY
          class Legacy
            #{nocov_marker}
            def obsolete
              raise NotImplementedError
            end
            #{nocov_marker}

            def live
              :live
            end
          end
        RUBY
      end

      def expected_legacy_deficits
        <<~MARKDOWN
          ## Coverage Deficits

          ### `legacy.rb`
          - `Legacy#live`
            - **Line Deficit:** [L9] `:live`

        MARKDOWN
      end

      it 'reports the deficit outside the region and the bypass with its directive text' do
        expected = expected_header('FAILED', '66.6%', '100.0%') + expected_legacy_deficits
        expect(format_and_read(legacy_result)).to(eq(expected + <<~MARKDOWN))
          ## Ignored Coverage Bypasses

          ### `legacy.rb`
          - `Legacy#obsolete`
            - **Bypass Present:** Coverage explicitly ignored via `#{nocov_marker}`.

        MARKDOWN
      end

      it 'omits the bypass section when bypass auditing is disabled' do
        config.include_bypasses = false
        expect(format_and_read(legacy_result))
          .to(eq(expected_header('FAILED', '66.6%', '100.0%') + expected_legacy_deficits))
      end

      it 'resolves the AST of a file once for both its deficits and its bypasses' do
        allow(described_class::ASTResolver).to(receive(:resolve).and_call_original)
        capture_stdout { formatter.format(legacy_result) }
        expect(described_class::ASTResolver).to(have_received(:resolve).with(legacy_path).once)
      end
    end

    context 'with a skip region wrapping only comments next to one wrapping code' do
      let(:notes_path) { write_source(tmpdir, 'notes.rb', notes_source) }
      let(:notes_result) do
        result_for(notes_path => { 'lines' => line_hits(15, covered: [1, 7, 12], missed: [8, 13]) })
      end

      def notes_source
        <<~RUBY
          class Notes
            #{nocov_marker}
            # Historical note kept for context.
            #{nocov_marker}

            #{nocov_marker}
            def obsolete
              raise NotImplementedError
            end
            #{nocov_marker}

            def live
              :live
            end
          end
        RUBY
      end

      it 'lists only the region that excludes code from the metrics as a bypass' do
        expect(format_and_read(notes_result)).to(eq(expected_header('FAILED', '66.6%', '100.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `notes.rb`
          - `Notes#live`
            - **Line Deficit:** [L13] `:live`

          ## Ignored Coverage Bypasses

          ### `notes.rb`
          - `Notes#obsolete`
            - **Bypass Present:** Coverage explicitly ignored via `#{nocov_marker}`.

        MARKDOWN
      end
    end

    # SimpleCov runs formatters from its at_exit hook, where an exception would fail an
    # otherwise passing test run.
    context 'when the report cannot be written' do
      let(:blocking_file) { File.join(tmpdir, 'blocker')          }
      let(:report_path)   { File.join(blocking_file, 'report.md') }

      before { File.write(blocking_file, '') }

      # The error the report's directory creation fails with, as this platform words it.
      def creation_failure
        Dir.mkdir(blocking_file)
      rescue SystemCallError => error
        error.message
      end

      def expected_warning
        "AI coverage digest could not be written to #{report_path} (#{creation_failure})\n"
      end

      it 'warns on STDERR, prints nothing on STDOUT and does not raise' do
        expect(capture_streams { formatter.format(calc_result) }).to(eq(['', expected_warning]))
      end

      it 'still echoes the digest to STDOUT when output_to_console is on' do
        config.output_to_console = true
        expect(capture_streams { formatter.format(calc_result) }).to(eq([expected_calc_digest, expected_warning]))
      end
    end

    # An IOError (a stream closed underneath the write) is not a SystemCallError, and no
    # filesystem arrangement provokes one, so the write itself is made to fail.
    context 'when the write itself fails with an IOError' do
      before do
        allow(File).to(receive(:write).and_call_original)
        allow(File).to(receive(:write).with(report_path, anything).and_raise(IOError, 'closed stream'))
      end

      it 'warns on STDERR instead of raising' do
        expect(capture_streams { formatter.format(calc_result) })
          .to(eq(['', "AI coverage digest could not be written to #{report_path} (closed stream)\n"]))
      end
    end
  end

  # The last resort behind the file-level guards: whatever else fails while the digest is built
  # or delivered is reported, never raised into SimpleCov's at_exit hook.
  describe 'a failure no file-level guard contains' do
    let(:builder_class) { described_class::MarkdownBuilder }

    # An error with a backtrace of its own: `raise` keeps a backtrace that is already set, so the
    # expected message holds no path of this machine.
    def failure(error_class, message)
      error_class.new(message).tap { |error| error.set_backtrace(%w[lib/header.rb:42 lib/builder.rb:7]) }
    end

    def expected_message(summary)
      "AI coverage digest could not be generated (#{summary})\n  lib/header.rb:42\n  lib/builder.rb:7\n"
    end

    def fail_the_build_with(error)
      allow(builder_class).to(receive(:new).and_raise(error))
    end

    it 'reports a stack overflow with its backtrace on STDERR, prints nothing on STDOUT and does not raise' do
      fail_the_build_with(failure(SystemStackError, 'stack level too deep'))
      expect(capture_streams { formatter.format(calc_result) })
        .to(eq(['', expected_message('SystemStackError: stack level too deep')]))
    end

    it 'reports any other error of the report the same way' do
      fail_the_build_with(failure(Encoding::CompatibilityError, 'incompatible encodings'))
      expect(capture_streams { formatter.format(calc_result) })
        .to(eq(['', expected_message('Encoding::CompatibilityError: incompatible encodings')]))
    end

    # JRuby raises a JVM stack overflow as a Java error that is no StandardError; a stand-in that
    # is none either shows that the guard lists every error of StackOverflow::ERRORS.
    it 'reports an overflow error of the engine that is neither a StandardError nor a SystemStackError' do
      engine_error = stub_const('EngineStackOverflow', Class.new(ScriptError))
      stub_const("#{described_class}::StackOverflow::ERRORS", [SystemStackError, engine_error])
      fail_the_build_with(failure(engine_error, 'JVM stack exhausted'))
      expect(capture_streams { formatter.format(calc_result) })
        .to(eq(['', expected_message('EngineStackOverflow: JVM stack exhausted')]))
    end

    it 'reports an error without a backtrace on one line' do
      fail_the_build_with(failure(TypeError, 'no implicit conversion').tap { |error| error.set_backtrace([]) })
      expect(capture_streams { formatter.format(calc_result) })
        .to(eq(['', "AI coverage digest could not be generated (TypeError: no implicit conversion)\n"]))
    end

    # The reader of the report is an agent that never sees STDERR: a digest left over from an
    # earlier run would be acted on as if it described this one.
    context 'when an earlier run left its digest at the destination' do
      before do
        capture_streams { formatter.format(calc_result) }
        fail_the_build_with(failure(NoMethodError, "undefined method 'render'"))
      end

      it 'replaces that digest with a notice that this run produced none' do
        capture_streams { formatter.format(calc_result) }
        expect(File.read(report_path)).to(eq(expected_failure_notice))
      end

      it 'announces nothing on STDOUT, and echoes nothing when output_to_console is on' do
        config.output_to_console = true
        expect(capture_streams { formatter.format(calc_result) })
          .to(eq(['', expected_message("NoMethodError: undefined method 'render'")]))
      end
    end

    context 'when the notice replacing the digest cannot be written either' do
      let(:blocking_file) { File.join(tmpdir, 'blocker')          }
      let(:report_path)   { File.join(blocking_file, 'report.md') }

      before do
        File.write(blocking_file, '')
        fail_the_build_with(failure(TypeError, 'no implicit conversion'))
      end

      it 'reports both failures on STDERR and does not raise' do
        _stdout, stderr = capture_streams { formatter.format(calc_result) }
        expect(stderr).to(
          start_with(expected_message('TypeError: no implicit conversion'))
                    .and(match(/^AI coverage digest could not be written to #{Regexp.escape(report_path)} \(.+\)\n\z/))
        )
      end
    end

    # SimpleCov creates its coverage directory when asked for the path, which the default
    # destination is derived from: the failure report must not raise while it looks for the
    # report to replace.
    context 'when the destination of the notice cannot even be determined' do
      before do
        described_class.reset_configuration!
        allow(SimpleCov).to(receive(:coverage_path).and_raise(Errno::EACCES, 'coverage'))
        fail_the_build_with(failure(TypeError, 'no implicit conversion'))
      end

      it 'reports both failures on STDERR and does not raise' do
        expect(capture_streams { formatter.format(calc_result) }).to(
          eq(
            [
              '',
              "#{expected_message('TypeError: no implicit conversion')}" \
                "AI coverage digest could not be written to its destination (Permission denied - coverage)\n"
                    ]
          )
        )
      end
    end

    # The digest is on disk before it is announced: a failure after the write (STDOUT closed
    # underneath the announcement) is reported, and the report of this run stays.
    context 'when the digest is written but cannot be announced' do
      # One instance for the stub and the call (the group's `formatter` builds a new one each time).
      let(:formatter) { described_class.new }

      before { allow(formatter).to(receive(:puts).and_raise(failure(Errno::EPIPE, 'STDOUT'))) }

      it 'reports the error on STDERR and does not raise' do
        expect(capture_streams { formatter.format(calc_result) })
          .to(eq(['', expected_message('Errno::EPIPE: Broken pipe - STDOUT')]))
      end

      it 'leaves the digest of this run at the destination' do
        capture_streams { formatter.format(calc_result) }
        expect(File.read(report_path)).to(eq(expected_calc_digest))
      end

      it 'reports an overflow error of the engine the same way' do
        engine_error = stub_const('EngineStackOverflow', Class.new(ScriptError))
        stub_const("#{described_class}::StackOverflow::ERRORS", [SystemStackError, engine_error])
        allow(formatter).to(receive(:puts).and_raise(failure(engine_error, 'JVM stack exhausted')))
        expect(capture_streams { formatter.format(calc_result) })
          .to(eq(['', expected_message('EngineStackOverflow: JVM stack exhausted')]))
      end
    end

    it 'lets an interrupt through' do
      allow(builder_class).to(receive(:new).and_raise(Interrupt))
      expect { formatter.format(calc_result) }
        .to(raise_error(Interrupt))
    end
  end

  describe 'report destination' do
    # Formats `result` with every relative directory creation or file write refused, so a
    # destination wrongly resolved against the working directory (a regression, or a mutant of
    # the path resolution) fails here instead of littering the checkout with `reports/` or
    # `ai_report.md`.
    def format_refusing_relative_paths(result)
      { FileUtils => :mkdir_p, File => :write }.each do |receiver, method_name|
        allow(receiver).to(receive(method_name).and_wrap_original) do |original, path, *arguments|
          raise(ArgumentError, "relative path #{path.inspect}") unless Pathname.new(path).absolute?

          original.call(path, *arguments)
        end
      end
      capture_stdout { formatter.format(result) }
    end

    it 'writes to ai_report.md inside SimpleCov.coverage_path when no report_path is configured' do
      described_class.reset_configuration!
      coverage_dir = File.join(tmpdir, 'custom_cov')
      allow(SimpleCov).to(receive(:coverage_path).and_return(coverage_dir))
      format_refusing_relative_paths(calc_result)
      expect(File.read(File.join(coverage_dir, 'ai_report.md'), encoding: Encoding::UTF_8)).to(eq(expected_calc_digest))
    end

    it 'resolves a relative report_path against SimpleCov.root' do
      config.report_path = 'reports/digest.md'
      format_refusing_relative_paths(calc_result)
      expect(
        File.read(
          File.join(tmpdir, 'reports', 'digest.md'),
          encoding: Encoding::UTF_8
        )
      ).to(eq(expected_calc_digest))
    end

    it 'uses an absolute report_path unchanged' do
      absolute = File.join(tmpdir, 'nested', 'abs_report.md')
      config.report_path = absolute
      format_refusing_relative_paths(calc_result)
      expect(File.read(absolute, encoding: Encoding::UTF_8)).to(eq(expected_calc_digest))
    end
  end

  describe 'bypass auditing of a file whose AST cannot be resolved' do
    it 'reports the raw deficits and no bypass for the skipped region' do
      source = "class Broken\n#{nocov_marker}\ndef skipped\nend\n#{nocov_marker}\ndef half\n  1 +\nend\n"
      broken_path = write_source(tmpdir, 'broken.rb', source)
      coverage = { 'lines' => [1, nil, 1, nil, nil, 1, 0, nil] }
      capture_stdout { formatter.format(result_for(broken_path => coverage)) }
      report = File.read(report_path, encoding: Encoding::UTF_8)
      expect(report).to(eq(expected_header('FAILED', '66.6%', '100.0%') + <<~MARKDOWN))
        ## Coverage Deficits

        ### `broken.rb`
          - **ERROR:** AST Parsing Failed. Showing raw line numbers instead.
          - **Line Deficit:** [L7] `1 +`

      MARKDOWN
    end
  end
end
