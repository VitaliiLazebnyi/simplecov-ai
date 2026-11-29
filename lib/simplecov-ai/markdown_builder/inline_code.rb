# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

module SimpleCov
  module Formatter
    class AIFormatter
      class MarkdownBuilder
        # Renders text as a CommonMark code span. The backtick fence is one longer than the
        # longest backtick run inside the text, and the content is space-padded when it starts
        # or ends with a backtick, so a backtick in a snippet, comment, path or method name
        # (`def `(cmd)`) can never close the span early and let the remainder render as Markdown.
        # CommonMark splits a document into lines before it looks for spans, so a line ending
        # inside the text - a newline in a `define_method("a\nb")` name or in a file name, a bare
        # carriage return in a source line - would end the list item and let the remainder be
        # read as blocks (a heading, a task item); each run of line endings ({LINE_ENDINGS}) is
        # therefore shown as one space, the way multi-line snippets are joined.
        module InlineCode
          extend T::Sig

          # The span standing in for empty text: two bare backticks are not a code span in
          # CommonMark and would render literally, while a span holding one space is.
          EMPTY_SPAN = '` `'
          private_constant(:EMPTY_SPAN)
          # A run of the characters a reader ends a line at: line feeds and carriage returns, as
          # CommonMark does, and the further ones Unicode names (vertical tab, form feed, next
          # line, line separator and paragraph separator), which a consumer splitting lines the
          # Unicode way would break at.
          LINE_ENDINGS = /[\n\v\f\r\u0085\u2028\u2029]+/.freeze
          private_constant(:LINE_ENDINGS)

          # @param text [String] The literal text to show; empty text renders as {EMPTY_SPAN}.
          # @return [String] The text, on one line, wrapped in a code span that is safe for any
          #   content.
          sig { params(text: String).returns(String) }
          def self.span(text)
            text.empty? ? EMPTY_SPAN : fenced(text.gsub(LINE_ENDINGS, ' '))
          end

          # @param line [String] Text without line endings.
          # @return [String] The text inside a backtick fence no backtick run in it can close.
          sig { params(line: String).returns(String) }
          def self.fenced(line)
            fence = '`' * ((line.scan(/`+/).map(&:length).max || 0) + 1)
            content = line.start_with?('`') || line.end_with?('`') ? " #{line} " : line
            "#{fence}#{content}#{fence}"
          end

          private_class_method :fenced
        end
      end
    end
  end
end
