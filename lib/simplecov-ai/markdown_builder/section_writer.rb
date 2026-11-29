# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

module SimpleCov
  module Formatter
    class AIFormatter
      class MarkdownBuilder
        # Writes one report section (`## Coverage Deficits`, `## Ignored Coverage Bypasses`)
        # through the {ReportBudget} at semantic-node granularity. The section heading travels
        # with the first file block so a heading never stands without content; each file block
        # is its heading plus one fragment per node, admitted one at a time. A node fragment the
        # budget rejects is cut to its heading and the lines that still fit, closed by a line
        # counting the ones left out ({CUT_TEMPLATE}), so one node larger than the whole
        # budget (a 900-line block of a never-loaded file) cannot empty the report. Truncation
        # therefore loses at most the tail of a single file: once a fragment is rejected the
        # section closes and later files are counted as omitted, which keeps the
        # "lowest-coverage files first" ordering promise intact.
        class SectionWriter
          extend T::Sig

          # Template for file-level headings in both sections
          FILE_HEADING_TEMPLATE = '### %s'
          private_constant(:FILE_HEADING_TEMPLATE)
          # Closing line of a node fragment that was cut short, counting the lines left out.
          CUT_TEMPLATE = "  - **Truncated:** %d more item(s) of this node omitted (size limit).\n"
          public_constant(:CUT_TEMPLATE)
          # The section heading while it is still to be written with the first block; empty after.
          Headings = T.type_alias { T::Array[String] }
          private_constant(:Headings)

          # Renders the heading line of a file block from the file's project-relative path.
          #
          # @param file [SimpleCov::SourceFile] The file the block describes.
          # @return [String] The `### ` heading with the path inside a code span.
          sig { params(file: SimpleCov::SourceFile).returns(String) }
          def self.file_heading(file)
            format(FILE_HEADING_TEMPLATE, InlineCode.span(file.project_filename.delete_prefix('/')))
          end

          # The leading lines of a node fragment that fit into the bytes left, together with the
          # closing {CUT_TEMPLATE} line, whose room is reserved at its widest (as if it counted
          # every line).
          #
          # @param entry_lines [Array<String>] The lines of the fragment, in order.
          # @param room [Integer] The bytes available for them and the closing line.
          # @return [Array<String>] The lines to keep; empty when not even the first one fits.
          sig { params(entry_lines: T::Array[String], room: Integer).returns(T::Array[String]) }
          def self.fitting_lines(entry_lines, room)
            room -= format(CUT_TEMPLATE, entry_lines.size).bytesize
            entry_lines.take_while { |entry_line| (room -= entry_line.bytesize) >= 0 }
          end

          # @param budget [ReportBudget] The budget every fragment is admitted through.
          # @param heading [String] The section heading, emitted with the first file block.
          sig { params(budget: ReportBudget, heading: String).void }
          def initialize(budget, heading)
            @budget = budget
            @pending_headings = T.let([heading], Headings)
            # Blocks written in full, and blocks attempted: both start at zero.
            @written_blocks = T.let(0, Integer)
            @attempted_blocks = T.let(@written_blocks, Integer)
          end

          # Writes a block per file, lowest-coverage first, rendering each file only while the
          # section is still open.
          #
          # @param files [Array<SimpleCov::SourceFile>] The files, in report order.
          # @yieldparam file [SimpleCov::SourceFile] A file to render.
          # @yieldreturn [Array<String>] Its node fragments.
          # @return [Integer] The number of files omitted or cut short.
          sig do
            params(
              files: T::Array[SimpleCov::SourceFile],
              blk: T.proc.params(file: SimpleCov::SourceFile).returns(T::Array[String])
            ).returns(Integer)
          end
          def write_files(files, &blk)
            files.each do |file|
              break if closed?

              write_file_block(SectionWriter.file_heading(file), yield(file))
            end
            files.size - @written_blocks
          end

          # Writes rendered file blocks in order.
          #
          # @param blocks [Array<Array(String, Array<String>)>] Each file's heading and node fragments.
          # @return [Integer] The number of blocks omitted or cut short.
          sig { params(blocks: T::Array[[String, T::Array[String]]]).returns(Integer) }
          def write_blocks(blocks)
            blocks.each { |file_heading, node_fragments| write_file_block(file_heading, node_fragments) }
            blocks.size - @written_blocks
          end

          private

          # A section closes at the first block the budget stops: every block attempted before
          # it was written in full.
          sig { returns(T::Boolean) }
          def closed?
            @attempted_blocks > @written_blocks
          end

          # Writes a file block: the heading together with the first node fragment, then each
          # further fragment while the budget admits it. A fragment the budget rejects is cut
          # short ({#cut}); the block is then not counted as written, which closes the section.
          # Nothing at all is written of a block whose heading and first node heading do not fit.
          #
          # @param file_heading [String] The `### ` heading line of the file.
          # @param node_fragments [Array<String>] One fragment per semantic node, in order.
          # @return [void]
          sig { params(file_heading: String, node_fragments: T::Array[String]).void }
          def write_file_block(file_heading, node_fragments)
            return if closed?

            @attempted_blocks += 1
            first_fragment, *further_fragments = node_fragments
            opened = write_opening("#{@pending_headings.join}#{file_heading}\n", first_fragment.to_s)
            @written_blocks += 1 if opened && write_further(further_fragments)
          end

          # Writes the opening of a block: its headings together with the first node fragment,
          # so no heading stands without content. A first fragment the budget rejects is cut
          # short, and the block ends there.
          #
          # @param headings [String] The pending section heading and the file heading.
          # @param first_fragment [String] The fragment of the file's first node.
          # @return [Boolean] Whether the first fragment was written whole.
          sig { params(headings: String, first_fragment: String).returns(T::Boolean) }
          def write_opening(headings, first_fragment)
            whole = @budget.admit("#{headings}#{first_fragment}")
            write_further([]) if !whole && cut(headings, first_fragment)
            whole
          end

          # Writes the fragments after an admitted opening while the budget admits them - the
          # first one it rejects is cut short - then the block's trailing blank line, which a
          # block cut short gets too so the next section starts on a fresh paragraph.
          sig { params(fragments: T::Array[String]).returns(T::Boolean) }
          def write_further(fragments)
            @pending_headings.clear
            complete = fragments.all? { |fragment| admit_or_cut(fragment) }
            @budget.write("\n")
            complete
          end

          # Writes a fragment after the block's opening: whole when the budget admits it, cut
          # short otherwise.
          #
          # @param fragment [String] The fragment of one node.
          # @return [Boolean] Whether the fragment was written whole.
          sig { params(fragment: String).returns(T::Boolean) }
          def admit_or_cut(fragment)
            whole = @budget.admit(fragment)
            cut('', fragment) unless whole
            whole
          end

          # Writes the head of a node fragment the budget rejected whole: its first line (the
          # node heading) and every further line that fits ({fitting_lines}), closed by the
          # {CUT_TEMPLATE} line.
          #
          # @param opening [String] What has to precede the fragment: the headings of a block's
          #   first fragment, nothing for a later one.
          # @param fragment [String] The rejected fragment, one Markdown line per entry.
          # @return [Boolean] Whether anything was written; false when not even the first line
          #   fits.
          sig { params(opening: String, fragment: String).returns(T::Boolean) }
          def cut(opening, fragment)
            entry_lines = fragment.lines
            kept_lines = SectionWriter.fitting_lines(entry_lines, @budget.remaining_bytes - opening.bytesize)
            return false if kept_lines.empty?

            @budget.admit("#{opening}#{kept_lines.join}#{format(CUT_TEMPLATE, entry_lines.size - kept_lines.size)}")
          end
        end
      end
    end
  end
end
