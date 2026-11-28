# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

module SimpleCov
  module Formatter
    class AIFormatter
      class MarkdownBuilder
        # Reads a file's source through the SourceFile SimpleCov already loaded - honouring the
        # shebang and encoding magic comment and transcoding to UTF-8 - instead of re-reading
        # the file from disk. Invalid byte sequences (which SimpleCov < 1.0 leaves in place) are
        # scrubbed so snippets can be stripped and joined without raising. The stored bytes are
        # read only to tell which branch columns still address that text ({byte_exact_columns}).
        module SourceLines
          extend T::Sig

          # @param file [SimpleCov::SourceFile] The file whose source is needed.
          # @return [Array<String>] The source lines (trailing newlines included), or an empty
          #   array when the source cannot be read.
          sig { params(file: SimpleCov::SourceFile).returns(T::Array[String]) }
          def self.of(file)
            file.src.map(&:scrub)
          rescue StandardError
            []
          end

          # Keeps the branch columns that address the text SimpleCov loaded. Ruby records a
          # branch's columns as byte offsets into the file as it is stored, while the loaded
          # lines are transcoded to UTF-8 (and scrubbed), so in a file with another
          # `# encoding:` every non-ASCII character before a branch shifts its slice. Columns are
          # therefore kept only for a branch whose line holds the same bytes in both forms; any
          # other branch quotes its whole line instead (SCAI-REQ-007).
          #
          # @param file [SimpleCov::SourceFile] The file the branches belong to.
          # @param source_lines [Array<String>] Its lines as {of} returned them.
          # @param branch_columns [Hash] The branch column map from {BranchEnricher}.
          # @return [Hash] The entries of `branch_columns` whose byte offsets hold in `source_lines`.
          sig do
            params(
              file: SimpleCov::SourceFile,
              source_lines: T::Array[String],
              branch_columns: BranchEnricher::ColumnMap
            ).returns(BranchEnricher::ColumnMap)
          end
          def self.byte_exact_columns(file, source_lines, branch_columns)
            stored_lines = stored(file)
            branch_columns.select do |branch, _columns|
              line_index = branch.start_line - 1
              stored_lines.at(line_index) == source_lines.at(line_index)&.b
            end
          end

          # @param file [SimpleCov::SourceFile] The file to read.
          # @return [Array<String>] The lines of the file byte for byte, as binary strings; empty
          #   when the file cannot be read.
          sig { params(file: SimpleCov::SourceFile).returns(T::Array[String]) }
          def self.stored(file)
            File.binread(file.filename).lines
          rescue SystemCallError
            []
          end

          private_class_method :stored
        end
      end
    end
  end
end
