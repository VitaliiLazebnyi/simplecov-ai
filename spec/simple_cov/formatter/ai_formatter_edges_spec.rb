# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'fileutils'
require 'tmpdir'

# Edge cases of the whole pipeline; part of every subject's selection under mutant (see
# spec/support/mutant_scopes.rb).
RSpec.describe(SimpleCov::Formatter::AIFormatter, mutant_expression: MutantScopes.spec_levels) do
  let(:tmpdir)      { Dir.mktmpdir('scai')           }
  let(:report_path) { File.join(tmpdir, 'report.md') }

  before do
    described_class.reset_configuration!
    described_class.configure { |config| config.report_path = report_path }
    allow(SimpleCov).to(receive(:root).and_return(tmpdir))
  end

  after do
    described_class.reset_configuration!
    FileUtils.remove_entry(tmpdir)
  end

  def resolve(code)
    described_class::ASTResolver.resolve(write_source(tmpdir, 'sample.rb', code))
  end

  def report_for(result)
    capture_stdout { described_class.new.format(result) }
    File.read(report_path, encoding: Encoding::UTF_8)
  end

  describe 'ASTResolver edge cases' do
    let(:metaprogrammed_constants) do
      [
        'main (Root Script Scope)',
        'Point (Struct)',
        'Point#dist (Instance Method)',
        'Cfg (Data)',
        'Cfg#url (Instance Method)',
        'Registry::Entry (Class)',
        'Registry::Entry#render (Instance Method)',
        'Box (Class)',
        'Box::Item (Struct)',
        'Box::Item#show (Instance Method)'
      ]
    end

    let(:rooted_definitions) do
      [
        'main (Root Script Scope)',
        'Conc (Module)',
        'Conc::Inner (Module)',
        'TopLevelThing (Class)',
        'TopLevelThing#work (Instance Method)',
        'Top::Level (Module)',
        'Conc::Inner::Nested (Class)',
        'Rooted (Struct)',
        'Rooted#show (Instance Method)',
        'Top::Entry (Class)'
      ]
    end

    let(:rooted_source) do
      <<~RUBY
        module Conc
          module Inner
            class ::TopLevelThing
              def work
              end
            end
            module ::Top::Level
            end
            class Nested
            end
            ::Rooted = Struct.new(:value) do
              def show
              end
            end
            ::Top::Entry = Class.new do
            end
          end
        end

      RUBY
    end

    it 'attributes a singleton method to its explicit foreign receiver' do
      nodes = resolve("class Patcher\n  def String.shout\n    upcase\n  end\nend\n")
      expect(nodes.map(&:name)).to(eq(['main', 'Patcher', 'String.shout']))
    end

    it 'attributes a singleton method on a variable to that variable, as for `class << obj`' do
      nodes = resolve(
        "class Holder\n  obj = Object.new\n  def obj.assist\n  end\n  def @registry.lookup\n  end\n  " \
          "class << obj\n    def serve\n    end\n  end\nend\n"
      )
      expect(nodes.map(&:name)).to(eq(['main', 'Holder', 'obj.assist', '@registry.lookup', 'obj.serve']))
    end

    it 'attributes a singleton method on any other receiver expression to the enclosing context' do
      nodes = resolve("class Holder\n  def (build).assist\n  end\nend\n")
      expect(nodes.map(&:name)).to(eq(['main', 'Holder', 'Holder.assist']))
    end

    it 'does not nest a definition rooted at the top level in the namespace it is written in' do
      nodes = resolve(rooted_source)
      expect(nodes.map { |node| "#{node.name} (#{node.type})" }).to(eq(rooted_definitions))
    end

    it 'attributes methods in Struct.new / Data.define / Class.new blocks to the assigned constant' do
      nodes = resolve(
        "Point = Struct.new(:x) do\n  def dist\n  end\nend\n" \
          "Cfg = Data.define(:h) do\n  def url\n  end\nend\n" \
          "Registry::Entry = Class.new do\n  def render\n  end\nend\n" \
          "class Box\n  Item = Struct.new(:v) do\n    def show\n    end\n  end\nend\n"
      )
      expect(nodes.map { |node| "#{node.name} (#{node.type})" }).to(eq(metaprogrammed_constants))
    end

    it 'does not treat non-class constant assignments as metaprogramming classes' do
      # A plain value, a safe-navigation block call, a receiverless call, a non-const receiver,
      # and a constant receiver with the wrong constructor must all be rejected, leaving only
      # the root scope.
      nodes = resolve(
        "PLAIN = 42\n" \
          "SAFE = obj&.each do\n  1\nend\n" \
          "BARE = build do\n  2\nend\n" \
          "MAPPED = [1].map do |i|\n  i\nend\n" \
          "WRONG = Struct.old do\n  3\nend\n" \
          "OTHER = Registry.new do\n  4\nend\n"
      )
      expect(nodes.map(&:name)).to(eq(['main']))
    end
  end

  describe 'configuration reset' do
    it 'restores defaults after reset_configuration!' do
      described_class.configure { |config| config.max_file_size_kb = 7 }
      described_class.reset_configuration!
      expect(described_class.configuration.max_file_size_kb).to(eq(50))
    end
  end

  describe 'source encodings' do
    # The branch data of `s ? :yes : :no_way` on the given line, its else arm missed, with the
    # byte offsets Ruby records: positions in the stored bytes.
    def ternary_branches(stored_source, line_number)
      taken_arm = branch_descriptor(stored_source, :then, 1, line_number, ':yes')
      missed_arm = branch_descriptor(stored_source, :else, 2, line_number, ':no_way')
      condition = branch_descriptor(stored_source, :if, 0, line_number, 's ? :yes : :no_way')
      { condition => { taken_arm => 1, missed_arm => 0 } }
    end

    def else_deficit(line_number, snippet)
      "  - **Branch Deficit:** [L#{line_number}] Missing coverage for `else` branch: `#{snippet}`\n"
    end

    it 'renders snippets from a source with a non-UTF-8 magic comment through SimpleCov\'s loader' do
      path = File.join(tmpdir, 'kana.rb')
      File.binwrite(path, "# encoding: Shift_JIS\ndef read\n  '\x82\xa0'\nend\n".b)
      expect(report_for(result_for(path => { 'lines' => [nil, 1, 0, nil] })))
        .to(match(/^  - \*\*Line Deficit:\*\* \[L3\] `'あ'`$/))
    end

    # Ruby records branch columns as byte offsets into the file as stored: four Latin-1 bytes
    # before the ternary are eight bytes of the UTF-8 text SimpleCov hands over.
    it 'quotes the whole line of a missed branch whose columns do not address the transcoded text' do
      source = "# encoding: ISO-8859-1\ns = \"\xE9\xE9\xE9\xE9\"; s ? :yes : :no_way\n".b
      path = File.join(tmpdir, 'latin1.rb')
      File.binwrite(path, source)
      expect(report_for(result_for(path => { 'lines' => [nil, 1], 'branches' => ternary_branches(source, 2) })))
        .to(end_with("- `main`\n#{else_deficit(2, 's = "éééé"; s ? :yes : :no_way')}\n"))
    end

    it 'quotes the exact arm of a missed branch after multibyte characters in a UTF-8 source' do
      source = "s = \"éééé\"; s ? :yes : :no_way\n"
      path = write_source(tmpdir, 'utf8.rb', source)
      expect(report_for(result_for(path => { 'lines' => [1], 'branches' => ternary_branches(source.b, 1) })))
        .to(end_with("- `main`\n#{else_deficit(1, ':no_way')}\n"))
    end

    # SimpleCov < 1.1 raises on invalid UTF-8 bytes itself (1.1 scrubs them).
    if SimpleCovFixtures.invalid_bytes_scrubbed?
      it 'renders a file whose comments carry stray non-UTF-8 bytes without raising' do
        path = File.join(tmpdir, 'latin.rb')
        File.binwrite(path, "# Latin-1 \xe9\ndef read\n  1\nend\n".b)
        result = result_for(path => { 'lines' => [nil, 1, 0, nil] })
        expect(report_for(result)).to(end_with("  - **Line Deficit:** [L3] `1`\n\n"))
      end
    end
  end

  describe 'line endings' do
    # SimpleCov reads sources in binary mode, so a CRLF file - every file written in text mode on
    # Windows - reaches the formatter with "\r\n" on each line; snippets are stripped of it.
    it 'renders the snippets of a CRLF source without carriage returns' do
      freeze_time
      path = write_source(tmpdir, 'crlf.rb', "def read\r\n  1\r\nend\r\n")
      deficits = "## Coverage Deficits\n\n### `crlf.rb`\n- `Object#read`\n  - **Line Deficit:** [L2] `1`\n\n"
      expect(report_for(result_for(path => { 'lines' => [1, 0, nil] })))
        .to(eq(expected_header('FAILED', '50.0%', '100.0%') + deficits))
    end
  end

  # CommonMark reads block structure line by line before it looks for code spans, so a line
  # ending inside a quoted value would end the list item and start whatever block follows it.
  describe 'line endings inside quoted values' do
    before { freeze_time }

    it 'keeps a source line holding bare carriage returns on one line, inside its span' do
      source = "def read\n  1 # ok\r## Injected Heading\r- [ ] injected task\nend\n"
      path = write_source(tmpdir, 'bare_cr.rb', source)
      expect(report_for(result_for(path => { 'lines' => [1, 0, nil] })))
        .to(eq(expected_header('FAILED', '50.0%', '100.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `bare_cr.rb`
          - `Object#read`
            - **Line Deficit:** [L2] `1 # ok ## Injected Heading - [ ] injected task`

        MARKDOWN
    end

    it 'keeps a dynamically defined method name holding newlines on one line, inside its span' do
      definition = 'define_singleton_method("evil\n\n## Owned heading\n\ntext")'
      path = write_source(tmpdir, 'inj.rb', "class Inj\n  #{definition} do\n    :never\n  end\nend\n")
      expect(report_for(result_for(path => { 'lines' => [1, 1, 0, nil, nil] })))
        .to(eq(expected_header('FAILED', '66.6%', '100.0%') + <<~MARKDOWN))
          ## Coverage Deficits

          ### `inj.rb`
          - `Inj.evil ## Owned heading text`
            - **Line Deficit:** [L3] `:never`

        MARKDOWN
    end
  end

  # SimpleCov releases before 1.1 raise ArgumentError from their own line classification when a
  # source line carries invalid UTF-8 bytes (1.1 scrubs the source first), so no formatter can
  # process such a project there; the example verifies the formatter's side where SimpleCov can.
end
