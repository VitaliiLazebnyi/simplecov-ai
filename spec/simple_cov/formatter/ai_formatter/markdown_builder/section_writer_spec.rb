# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'stringio'
require 'tmpdir'

RSpec.describe(SimpleCov::Formatter::AIFormatter::MarkdownBuilder::SectionWriter) do
  let(:buffer) { StringIO.new }
  # A 1 kB budget with the notice reserve leaves roughly 700 admissible bytes.
  let(:budget) { SimpleCov::Formatter::AIFormatter::MarkdownBuilder::ReportBudget.new(buffer, 1, 0) }
  let(:writer) { described_class.new(budget, "## Section\n\n") }

  # The line closing a node fragment that was cut short.
  def cut_line(omitted_lines)
    format(described_class::CUT_TEMPLATE, omitted_lines)
  end

  describe '#write_blocks' do
    it 'emits the section heading with the first block and separates blocks with a blank line' do
      omitted = writer.write_blocks([['### `a.rb`', ["- `A`\n"]], ['### `b.rb`', ["- `B`\n", "- `C`\n"]]])
      expect([buffer.string, omitted]).to(eq(["## Section\n\n### `a.rb`\n- `A`\n\n### `b.rb`\n- `B`\n- `C`\n\n", 0]))
    end

    it 'writes nothing when the very first block does not fit, and counts every block as omitted' do
      omitted = writer.write_blocks([['### `a.rb`', ['x' * 800]], ['### `b.rb`', ['tiny']]])
      expect([buffer.string, omitted]).to(eq(['', 2]))
    end

    it 'cuts a block short at node granularity, keeps the blank line and counts the block as omitted' do
      omitted = writer.write_blocks([['### `a.rb`', ["#{'a' * 400}\n", "#{'b' * 400}\n", "#{'c' * 10}\n"]]])
      expect([buffer.string, omitted]).to(eq(["## Section\n\n### `a.rb`\n#{'a' * 400}\n\n", 1]))
    end

    it 'does not add a separator when a later block is rejected outright' do
      omitted = writer.write_blocks([['### `a.rb`', ["#{'a' * 300}\n"]], ['### `b.rb`', ["#{'b' * 500}\n"]]])
      expect([buffer.string, omitted]).to(eq(["## Section\n\n### `a.rb`\n#{'a' * 300}\n\n", 1]))
    end

    it 'writes no later block once a block was cut short, however small' do
      blocks = [['### `a.rb`', ["#{'a' * 400}\n", "#{'b' * 400}\n"]], ['### `b.rb`', ['tiny']]]
      expect([writer.write_blocks(blocks), buffer.string]).to(eq([2, "## Section\n\n### `a.rb`\n#{'a' * 400}\n\n"]))
    end

    it 'writes nothing of a block without fragments whose heading does not fit, and does not raise' do
      omitted = writer.write_blocks([["### `#{'x' * 800}`", []]])
      expect([buffer.string, omitted]).to(eq(['', 1]))
    end

    context 'when a node fragment of several lines does not fit' do
      let(:opening) { "## Section\n\n### `a.rb`\n- `A`\n" }
      # The bytes left for one more line once the opening, a 100-byte line and the closing line
      # of the cut are written.
      let(:spare_bytes) { budget.remaining_bytes - opening.bytesize - 100 - cut_line(1).bytesize }

      def write_node(*further_lines)
        writer.write_blocks([['### `a.rb`', ["- `A`\n#{'a' * 99}\n#{further_lines.join}"]], ['### `b.rb`', ['tiny']]])
      end

      it 'keeps the node heading and every line that fits, a line filling the budget exactly included' do
        exact_line = "#{'b' * (spare_bytes - 1)}\n"
        omitted = write_node(exact_line, "#{'c' * 100}\n")
        expect([buffer.string, omitted, budget.remaining_bytes])
          .to(eq(["#{opening}#{'a' * 99}\n#{exact_line}#{cut_line(1)}\n", 2, -1]))
      end

      it 'leaves out a line one byte too long, every line after it and every later block' do
        omitted = write_node("#{'b' * spare_bytes}\n", "#{'c' * 100}\n")
        expect([buffer.string, omitted]).to(eq(["#{opening}#{'a' * 99}\n#{cut_line(2)}\n", 2]))
      end

      # Eleven lines: the closing line could need two digits, and its room is reserved for
      # that although it ends up naming nine.
      it 'reserves the room of the closing line at its widest' do
        omitted = write_node("#{'b' * (spare_bytes - 1)}\n", *Array.new(8, "#{'c' * 20}\n"))
        expect([buffer.string, omitted]).to(eq(["#{opening}#{'a' * 99}\n#{cut_line(9)}\n", 2]))
      end
    end

    it 'cuts a later node fragment short as well, without repeating the headings' do
      first_node = "- `A`\n#{'a' * 400}\n"
      cut_node = "- `B`\n  - b\n#{'b' * 400}\n  - c\n"
      blocks = [['### `a.rb`', [first_node, cut_node, "- `C`\n"]], ['### `b.rb`', ['tiny']]]
      expect([writer.write_blocks(blocks), buffer.string])
        .to(eq([2, "## Section\n\n### `a.rb`\n#{first_node}- `B`\n  - b\n#{cut_line(2)}\n"]))
    end

    it 'emits the section heading once, with the first block only' do
      writer.write_blocks([['### `a.rb`', ["- `A`\n"]]])
      writer.write_blocks([['### `b.rb`', ["- `B`\n"]]])
      expect(buffer.string).to(eq("## Section\n\n### `a.rb`\n- `A`\n\n### `b.rb`\n- `B`\n\n"))
    end
  end

  describe '#write_files' do
    let(:tmpdir) { Dir.mktmpdir('scai') }
    let(:files) do
      %w[a b c].map { |name| source_file(write_source(tmpdir, "#{name}.rb", "1\n"), { 'lines' => [0] }) }
    end

    before { allow(SimpleCov).to(receive(:root).and_return(tmpdir)) }

    after { FileUtils.remove_entry(tmpdir) }

    it 'renders and writes each file under its heading' do
      omitted = writer.write_files(files.first(2)) { |file| ["- `#{File.basename(file.filename)}`\n"] }
      expect([buffer.string, omitted])
        .to(eq(["## Section\n\n### `a.rb`\n- `a.rb`\n\n### `b.rb`\n- `b.rb`\n\n", 0]))
    end

    it 'stops rendering once the section is closed and counts the files left out' do
      rendered = []
      omitted =
        writer.write_files(files) do |file|
          rendered << File.basename(file.filename)
          [rendered.size == 1 ? "#{'a' * 400}\n#{'b' * 400}\n" : "- tiny\n"]
        end
      expect([rendered, omitted, buffer.string])
        .to(eq([['a.rb'], 3, "## Section\n\n### `a.rb`\n#{'a' * 400}\n#{cut_line(1)}\n"]))
    end
  end

  it 'renders a file heading from the project-relative path inside a code span' do
    Dir.mktmpdir('scai') do |tmpdir|
      allow(SimpleCov).to(receive(:root).and_return(tmpdir))
      path = write_source(tmpdir, 'weird`name.rb', "1\n")
      expect(described_class.file_heading(source_file(path, { 'lines' => [1] }))).to(eq('### ``weird`name.rb``'))
    end
  end

  it 'drops the leading slash SimpleCov < 1.0 keeps on the project-relative path' do
    Dir.mktmpdir('scai') do |tmpdir|
      file = source_file(write_source(tmpdir, 'legacy.rb', "1\n"), { 'lines' => [1] })
      allow(file).to(receive(:project_filename).and_return('/lib/legacy.rb'))
      expect(described_class.file_heading(file)).to(eq('### `lib/legacy.rb`'))
    end
  end
end
