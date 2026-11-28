# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

require 'parser'
require_relative 'ast_resolver/bypass_scanner'
require_relative 'ast_resolver/dynamic_method_resolver'
require_relative 'ast_resolver/metaclass_resolver'
require_relative 'ast_resolver/method_kind'
require_relative 'ast_resolver/node_children'
require_relative 'ast_resolver/node_classifier'
require_relative 'ast_resolver/parser_backend'
require_relative 'ast_resolver/receiver_resolver'
require_relative 'ast_resolver/semantic_node'
require_relative 'line_span'

module SimpleCov
  module Formatter
    class AIFormatter
      # Employs statically-parsed Abstract Syntax Tree processing (Prism's `parser`-compatible
      # translation where available, the `parser` gem otherwise) to correlate raw line-based
      # deficits with high-level semantically meaningful concepts like Classes and Methods. This
      # negates the line-number volatility often experienced by Large Language Models when
      # patching test coverage.
      class ASTResolver
        extend T::Sig

        # Orchestrates the initial mapping algorithm on a target file to extract structural
        # metadata. The first node is always the synthetic root scope (`main`) spanning the
        # whole file, followed by the file's classes, modules and methods in source order.
        #
        # @param file_path [String] The absolute path to the Ruby script to parse.
        # @return [Array<SemanticNode>] The root scope followed by every resolvable structural
        #   entity in pre-order; empty when the file does not exist.
        # @raise [Parser::SyntaxError] When the file is not valid Ruby.
        sig { params(file_path: String).returns(T::Array[SemanticNode]) }
        def self.resolve(file_path)
          return [] unless File.exist?(file_path)

          source = read_source(file_path)
          buffer = Parser::Source::Buffer.new(file_path, source: source)

          [SemanticNode.root(source.lines.size)] + new.traverse(ParserBackend.parse(buffer))
        end

        # {resolve} for the formatter, which degrades a file it cannot resolve to its raw line
        # numbers instead of failing the report. An expression nested deeper than the stack
        # allows (a generated `a + b + c ...` chain of thousands of terms) overflows the parser's
        # or {#traverse}'s recursion with a `SystemStackError` - an `Exception` a `StandardError`
        # rescue lets through - and counts as a file that cannot be parsed.
        #
        # @param file_path [String] The absolute path to the Ruby script to parse.
        # @return [Array<SemanticNode>, nil] The nodes, or nil when the file cannot be read or
        #   parsed.
        sig { params(file_path: String).returns(T.nilable(T::Array[SemanticNode])) }
        def self.try_resolve(file_path)
          resolve(file_path)
        rescue StandardError, SystemStackError
          nil
        end

        # Reads the file as bytes, tagged UTF-8 (Ruby's default source encoding) when they form
        # valid UTF-8 and left binary otherwise so the parser can still recover the structure
        # of a file with stray bytes. A `# encoding:` magic comment or byte-order mark is
        # honoured by the source buffer, which transcodes such files before parsing.
        #
        # @param file_path [String] The path of the file to read.
        # @return [String] The source bytes with their encoding tag.
        sig { params(file_path: String).returns(String) }
        def self.read_source(file_path)
          source = File.binread(file_path).force_encoding(Encoding::UTF_8)
          source.valid_encoding? ? source : source.force_encoding(Encoding::BINARY)
        end

        # Recursively navigates an abstract node hierarchy, building SemanticNodes mappings
        # around modules, classes, singleton, and instance methods while aggregating parent paths.
        #
        # @param node [Parser::AST::Node] The root AST node from which traversal executes.
        # @param context [String] An accumulated identifier linking namespaces to inner entities.
        # @param kind [MethodKind] The kind of method a plain `def` defines in the current
        #   lexical scope: {MethodKind::SINGLETON} inside a singleton class (`class << self`).
        # @return [Array<SemanticNode>] Accumulation of all sub-tree defined endpoints.
        sig do
          params(node: T.nilable(Parser::AST::Node), context: String, kind: MethodKind).returns(T::Array[SemanticNode])
        end
        def traverse(node, context = '', kind: MethodKind::INSTANCE)
          return [] unless node

          child_context, semantic_node, child_kind = NodeClassifier.classify(node, context, kind)
          nested = NodeChildren.nodes(node).flat_map { |child| traverse(child, child_context, kind: child_kind) }
          [semantic_node].compact + nested
        end
      end
    end
  end
end
