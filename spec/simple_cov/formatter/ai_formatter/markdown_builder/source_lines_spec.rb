# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'fileutils'
require 'tmpdir'

RSpec.describe(SimpleCov::Formatter::AIFormatter::MarkdownBuilder::SourceLines) do
  let(:tmpdir) { Dir.mktmpdir('scai')                                                                           }
  let(:file)   { source_file(write_source(tmpdir, 'lines.rb', "def a\n  1\nend\n"), { 'lines' => [1, 1, nil] }) }

  after { FileUtils.remove_entry(tmpdir) }

  it 'returns the lines SimpleCov loaded, trailing newlines included' do
    expect(described_class.of(file)).to(eq(["def a\n", "  1\n", "end\n"]))
  end

  # SimpleCov reads sources in binary mode, so a CRLF file - every file written in text mode on
  # Windows - reaches the formatter with its carriage returns.
  it 'returns CRLF line terminators as the file has them' do
    crlf = source_file(write_source(tmpdir, 'crlf.rb', "def a\r\n  1\r\nend\r\n"), { 'lines' => [1, 1, nil] })
    expect(described_class.of(crlf)).to(eq(["def a\r\n", "  1\r\n", "end\r\n"]))
  end

  it 'scrubs invalid byte sequences SimpleCov < 1.1 leaves in the source' do
    allow(file).to(receive(:src).and_return(["# Latin-1 \xe9\n", "1\n"]))
    expect(described_class.of(file)).to(eq(["# Latin-1 �\n", "1\n"]))
  end

  # Ruby records branch columns as byte offsets into the stored file; they address the UTF-8
  # text SimpleCov loaded only on a line that holds the same bytes in both forms.
  describe '.byte_exact_columns' do
    let(:latin1_source) { "# encoding: ISO-8859-1\nplain ? 1 : 2\ns = \"\xE9\"; s ? 3 : 4\n".b }
    let(:latin1_file) do
      arms = { [:then, 1, 2, 8, 2, 9] => 0, [:else, 2, 3, 17, 3, 18] => 0, [:else, 3, 9, 0, 9, 1] => 0 }
      coverage = { 'lines' => [nil, 1, 1], 'branches' => { [:if, 0, 2, 0, 3, 18] => arms } }
      source_file(write_source(tmpdir, 'latin1.rb', latin1_source), coverage)
    end
    let(:columns) { latin1_file.branches.to_h { |branch| [branch, [branch.start_line, branch.end_line]] } }

    def kept_lines(source_lines)
      described_class.byte_exact_columns(latin1_file, source_lines, columns).keys.map(&:start_line)
    end

    it 'keeps the columns of a branch on a line stored as loaded, or outside both, and drops a transcoded line\'s' do
      expect([kept_lines(described_class.of(latin1_file)), columns.size]).to(eq([[2, 9], 3]))
    end

    it 'compares bytes, whatever encoding the loaded line is tagged with' do
      loaded = latin1_source.lines.map { |line| line.dup.force_encoding(Encoding::ISO_8859_1) }
      expect(kept_lines(loaded)).to(eq([2, 3, 9]))
    end

    it 'drops every column of a line that exists when the stored file cannot be read' do
      loaded = described_class.of(latin1_file)
      FileUtils.rm(latin1_file.filename)
      expect(kept_lines(loaded)).to(eq([9]))
    end
  end

  it 'returns no lines when the source cannot be read' do
    allow(file).to(receive(:src).and_raise(Errno::EACCES))
    expect(described_class.of(file)).to(eq([]))
  end
end
