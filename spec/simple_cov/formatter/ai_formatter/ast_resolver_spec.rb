# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'fileutils'
require 'tmpdir'

RSpec.describe(SimpleCov::Formatter::AIFormatter::ASTResolver) do
  let(:tmpdir)       { Dir.mktmpdir                                                          }
  let(:fixture_path) { File.expand_path('../../../fixtures/resolver_constructs.rb', __dir__) }

  after { FileUtils.remove_entry(tmpdir) }

  def resolve(code)
    path = File.join(tmpdir, 'sample.rb')
    File.binwrite(path, code)
    described_class.resolve(path)
  end

  def resolve_quietly(code)
    resolve(code)
  rescue Parser::SyntaxError
    nil
  end

  def syntax_error_for(code)
    resolve(code)
    nil
  rescue Parser::SyntaxError => error
    error
  end

  def node_table(nodes)
    nodes.map { |node| [node.name, node.type, node.start_line, node.end_line] }
  end

  # Nested defs inside a method, a `def self.` method and a define_method block, all within
  # `class << self`.
  def singleton_scoped_source
    <<~RUBY
      class Host
        class << self
          def outer
            def inner
            end
          end

          def self.meta
            def inner_meta
            end
          end

          define_method(:dynamic) do
            def inner_dynamic
            end
          end
        end
      end
    RUBY
  end

  describe '.try_resolve' do
    def try_resolve(code)
      path = File.join(tmpdir, 'sample.rb')
      File.binwrite(path, code)
      described_class.try_resolve(path)
    end

    it 'resolves a valid file to its nodes' do
      expect(node_table(try_resolve("class Host\nend\n")))
        .to(eq([['main', 'Root Script Scope', 1, 2], ['Host', 'Class', 1, 2]]))
    end

    it 'is nil for a file that is not valid Ruby' do
      expect(try_resolve("class Broken\n  def half\n    1 +\n  end\n")).to(be_nil)
    end

    # Whether the parser backend of this run gets through a chain of 20,000 operators: Prism's
    # translation layer recurses once per nesting level and overflows the stack on it, while the
    # `parser` gem's own grammars do not recurse. (Asked of the selected grammar instead of
    # parsing the chain a second time: TruffleRuby does not always survive that overflow.)
    def backend_parses_deep_nesting?
      !described_class::ParserBackend::GRAMMAR.name.start_with?('Prism::')
    end

    # 20,000 left-nested operators: a tree as deep as the chain is long. Where the backend
    # overflows the stack parsing it - a real stack overflow (SystemStackError, or the Java error
    # on JRuby), which a StandardError rescue does not contain - the file is unresolved; where
    # the backend parses it, the resolver's own walk gets through it as well.
    it 'resolves an expression nested deeper than the stack allows, or is nil when the backend cannot parse it' do
      code = "def deep\n  #{Array.new(20_000, '1').join(' + ')}\nend\n"
      resolved = [['main', 'Root Script Scope', 1, 3], ['Object#deep', 'Instance Method', 1, 3]]
      expect(
        try_resolve(code)&.then do |nodes|
          node_table(nodes)
        end
      ).to(eq(backend_parses_deep_nesting? ? resolved : nil))
    end

    # (The grammar's constructor is stubbed, not ParserBackend.parse: replacing a method whose
    # signature sorbet-runtime has not evaluated yet makes it warn.)
    it 'is nil when the backend overflows the stack' do
      allow(described_class::ParserBackend::GRAMMAR)
        .to(receive(:new).and_raise(SystemStackError, 'stack level too deep'))
      expect(try_resolve("class Host\nend\n")).to(be_nil)
    end

    # JRuby's Java error is no StandardError (nor even a Ruby Exception subclass); a stand-in
    # that is none either shows that the rescue lists every error of StackOverflow::ERRORS.
    it 'is nil when the backend overflows with an error of the engine that is not a SystemStackError' do
      engine_error = Class.new(ScriptError)
      stub_const('SimpleCov::Formatter::AIFormatter::StackOverflow::ERRORS', [SystemStackError, engine_error])
      allow(described_class::ParserBackend::GRAMMAR).to(receive(:new).and_raise(engine_error))
      expect(try_resolve("class Host\nend\n")).to(be_nil)
    end
  end

  describe '#traverse' do
    # The walk keeps the nodes still to visit on the heap: a tree nested far deeper than any
    # call stack (100,000 levels; MRI overflows a recursive walk after about 10,000) is walked
    # to its innermost node.
    it 'walks a tree nested deeper than the call stack allows' do
      buffer = Parser::Source::Buffer.new('deep.rb', source: "def innermost\nend\n")
      innermost = described_class::ParserBackend.parse(buffer)
      tree = 100_000.times.reduce(innermost) { |acc, _elem| Parser::AST::Node.new(:begin, [acc]) }
      expect(described_class.new.traverse(tree).map(&:name)).to(eq(['Object#innermost']))
    end

    it 'is empty for an absent tree (an empty or comment-only source)' do
      expect(described_class.new.traverse(nil)).to(eq([]))
    end

    def parsed(source)
      described_class::ParserBackend.parse(Parser::Source::Buffer.new('scope.rb', source: source))
    end

    it 'names the definitions of a tree after the context and the method kind it is given' do
      resolver = described_class.new
      singleton = described_class::MethodKind::SINGLETON
      trees = [
        resolver.traverse(parsed("def first\nend\ndef second\nend\n")),
        resolver.traverse(parsed("def inner\nend\n"), 'Outer'),
        resolver.traverse(parsed("def inner\nend\n"), 'Outer', kind: singleton)
      ]
      names = trees.map { |nodes| nodes.map(&:name) }
      expect(names).to(eq([%w[Object#first Object#second], ['Outer#inner'], ['Outer.inner']]))
    end
  end

  describe '.resolve' do
    let(:host_inner_row) { ['Host#inner', 'Instance Method', 3, 4] }
    let(:host_rows)      { [['main', 'Root Script Scope', 1, 6], ['Host', 'Class', 1, 6]] }

    context 'with the resolver fixture' do
      let(:nodes) { described_class.resolve(fixture_path) }
      let(:expected_method_names) do
        %w[
          version
          helper
          distance
          literal_symbol
          braced
          numbered
          build
          singleton_scoped
          relay
          assist
          make
          opaque
          initialize
          install
          lookup
          registered
        ]
      end
      let(:expected_table) do
        [
          ['main', 'Root Script Scope', 1, 114],
          ['Versioned', 'Module', 14, 22],
          ['Versioned#version', 'Instance Method', 19, 21],
          ['Mixin', 'Module', 24, 28],
          ['Mixin#helper', 'Instance Method', 25, 27],
          ['Point', 'Struct', 30, 34],
          ['Point#distance', 'Instance Method', 31, 33],
          ['PAIR', 'Struct', 36, 36],
          ['Dynamic', 'Class', 39, 65],
          ['Dynamic#literal_symbol', 'Instance Method', 40, 42],
          ['Dynamic#braced', 'Instance Method', 44, 44],
          ['Dynamic#numbered', 'Instance Method', 46, 46],
          ['Dynamic.build', 'Singleton Method', 48, 50],
          ['Dynamic.singleton_scoped', 'Singleton Method', 63, 63],
          ['Delegator', 'Class', 68, 74],
          ['Delegator#relay', 'Instance Method', 69, 73],
          ['Registrar', 'Class', 77, 114],
          ['handler.assist', 'Singleton Method', 80, 82],
          ['Delegator.make', 'Singleton Method', 86, 88],
          ['Registrar#opaque', 'Instance Method', 92, 94],
          ['Registrar#initialize', 'Instance Method', 97, 99],
          ['Registrar#install', 'Instance Method', 101, 107],
          ['@store.lookup', 'Singleton Method', 103, 105],
          ['Registrar.registered', 'Singleton Method', 110, 112]
        ]
      end

      it 'derives the exact node table in source order, root scope first' do
        expect(node_table(nodes)).to(eq(expected_table))
      end

      it 'types only the first node as the root scope' do
        root_flags = nodes.map { |node| node.type == described_class::SemanticNode::ROOT_TYPE }
        expect(root_flags).to(eq([true] + Array.new(nodes.size - 1, false)))
      end

      it 'gives exactly the instance and singleton methods their bare method name' do
        method_nodes = nodes.select { |node| node.type.end_with?('Method') }
        expect([nodes.filter_map(&:method_name), method_nodes.map(&:method_name)]).to(
          eq([expected_method_names, expected_method_names])
        )
      end

      it 'exposes each node\'s lines as an inclusive range' do
        expect(nodes[2].line_range).to(eq(19..21))
      end
    end

    it 'reads valid UTF-8 as UTF-8 and stray bytes as binary' do
      utf8_path = File.join(tmpdir, 'utf8.rb')
      File.binwrite(utf8_path, "# UTF-8 \u00e9\n".b)
      latin1_path = File.join(tmpdir, 'latin1.rb')
      File.binwrite(latin1_path, "# Latin-1 \xe9\n".b)
      encodings = [described_class.read_source(utf8_path).encoding, described_class.read_source(latin1_path).encoding]
      expect(encodings).to(eq([Encoding::UTF_8, Encoding::BINARY]))
    end

    it 'returns an empty array for a missing file' do
      expect(described_class.resolve(File.join(tmpdir, 'missing.rb'))).to(eq([]))
    end

    it 'returns only a root scope spanning line 1 for an empty file' do
      expect(node_table(resolve(''))).to(eq([['main', 'Root Script Scope', 1, 1]]))
    end

    it 'spans every line of a comment-only file with the root scope' do
      expect(node_table(resolve("# one\n# two\n"))).to(eq([['main', 'Root Script Scope', 1, 2]]))
    end

    it 'counts a final line that lacks a trailing newline' do
      expect(node_table(resolve("def solo\nend"))).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 2],
            ['Object#solo', 'Instance Method', 1, 2]
          ]
        )
      )
    end

    it 'names a define_method block by its string literal name' do
      nodes = resolve("class Named\n  define_method('by_string') { 1 }\nend\n")
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 3],
            ['Named', 'Class', 1, 3],
            ['Named#by_string', 'Instance Method', 2, 2]
          ]
        )
      )
    end

    it 'treats define_method with an explicit self receiver like the receiverless form' do
      nodes = resolve("class Named\n  self.define_method(:explicit) do\n    1\n  end\nend\n")
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 5],
            ['Named', 'Class', 1, 5],
            ['Named#explicit', 'Instance Method', 2, 4]
          ]
        )
      )
    end

    it 'leaves a block-less define_method call transparent' do
      nodes = resolve("class Named\n  define_method(:alias_like, instance_method(:other))\nend\n")
      expect(node_table(nodes)).to(eq([['main', 'Root Script Scope', 1, 3], ['Named', 'Class', 1, 3]]))
    end

    it 'recognizes a builder block written with the it parameter' do
      # Ruby 3.4 `it` blocks; older grammars parse the same source as an ordinary block.
      nodes = resolve("Q2 = Struct.new(:a) { it }\n")
      expect(node_table(nodes)).to(eq([['main', 'Root Script Scope', 1, 1], ['Q2', 'Struct', 1, 1]]))
    end

    it 'accepts string literals whose escapes are invalid in UTF-8, as MRI does' do
      nodes = resolve("class Bytes\n  def mask\n    \"\\xf0-\\xff\"\n  end\nend\n")
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 5],
            ['Bytes', 'Class', 1, 5],
            ['Bytes#mask', 'Instance Method', 2, 4]
          ]
        )
      )
    end

    it 'honours an encoding magic comment for a non-UTF-8 source' do
      nodes = resolve("# encoding: Shift_JIS\nclass Kana\n  def read\n    '\x82\xa0'\n  end\nend\n".b)
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 6],
            ['Kana', 'Class', 2, 6],
            ['Kana#read', 'Instance Method', 3, 5]
          ]
        )
      )
    end

    it 'keeps the structure of a file whose comments contain stray non-UTF-8 bytes' do
      nodes = resolve("# Latin-1 \xe9\nclass Latin\n  def read\n    1\n  end\nend\n".b)
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 6],
            ['Latin', 'Class', 2, 6],
            ['Latin#read', 'Instance Method', 3, 5]
          ]
        )
      )
    end

    it 'raises Parser::SyntaxError for invalid Ruby, naming the file in the diagnostic' do
      error = syntax_error_for("class Broken\nend def =")
      expect([error.class, error.diagnostic.location.source_buffer.name])
        .to(eq([Parser::SyntaxError, File.join(tmpdir, 'sample.rb')]))
    end

    it 'leaves a block on a call that defines no method transparent even when its argument is a literal' do
      nodes = resolve("class Named\n  register(:hook) do\n    def inner\n    end\n  end\nend\n")
      expect(node_table(nodes)).to(
        eq(
          [
            ['main', 'Root Script Scope', 1, 6],
            ['Named', 'Class', 1, 6],
            ['Named#inner', 'Instance Method', 3, 4]
          ]
        )
      )
    end

    it 'does not mistake a method named like a builder for one' do
      nodes = resolve("Shape = factory.Struct.new(:x) do\n  def area\n  end\nend\n")
      expect(node_table(nodes)).to(eq([['main', 'Root Script Scope', 1, 4], ['Object#area', 'Instance Method', 2, 3]]))
    end

    it 'prints no diagnostic to STDERR for invalid Ruby' do
      expect { resolve_quietly("class Broken\nend def =") }
        .not_to(output.to_stderr)
    end

    it 'prints no warning to STDERR for code the grammar merely warns about' do
      expect { resolve("def ambiguous\n  puts -1\nend\n") }
        .not_to(output.to_stderr)
    end

    context 'when resolving modules, methods and singleton classes' do
      let(:nodes) do
        resolve(<<~RUBY)
          module Analytics
            class Event
              def tracked
              end

              class << self
                def singleton_tracked
                end
              end
            end
          end
        RUBY
      end

      it 'lists the root scope, module, class and methods in source order with their types' do
        names = %w[main Analytics Analytics::Event Analytics::Event#tracked Analytics::Event.singleton_tracked]
        types = ['Root Script Scope', 'Module', 'Class', 'Instance Method', 'Singleton Method']
        expect([nodes.map(&:name), nodes.map(&:type)]).to(eq([names, types]))
      end
    end

    # Ruby defines a def nested in a method body (or a define_method block) on the class open
    # at that point: the lexical class, or its singleton class inside `class << self`.
    it 'attributes a def nested in an instance method body to the class as an instance method' do
      nodes = resolve("class Host\n  def outer\n    def inner\n    end\n  end\nend\n")
      expect(node_table(nodes)).to(eq([*host_rows, ['Host#outer', 'Instance Method', 2, 5], host_inner_row]))
    end

    it 'attributes a def nested in a `def self.` body to the class as an instance method' do
      nodes = resolve("class Host\n  def self.outer\n    def inner\n    end\n  end\nend\n")
      expect(node_table(nodes)).to(eq([*host_rows, ['Host.outer', 'Singleton Method', 2, 5], host_inner_row]))
    end

    it 'attributes defs nested in `class << self` method bodies to the singleton class' do
      expect(resolve(singleton_scoped_source).map(&:name))
        .to(eq(%w[main Host Host.outer Host.inner Host.meta Host.inner_meta Host.dynamic Host.inner_dynamic]))
    end

    it 'preserves the full namespace of a compact class definition' do
      nodes = resolve("class Outer::Inner\n  def probe\n  end\nend\n")
      expect(nodes.map(&:name)).to(eq(['main', 'Outer::Inner', 'Outer::Inner#probe']))
    end

    # Ruby defines a top-level `def` as a private instance method of Object (the owner SimpleCov's
    # method coverage reports) and a top-level `def self.` as a singleton method of `main`.
    it 'names top-level methods after their owners: Object for a def, main for a singleton definition' do
      nodes = resolve("def root_method\nend\n\ndef self.root_class_method\nend\n")
      expect(nodes.map(&:name)).to(eq(['main', 'Object#root_method', 'main.root_class_method']))
    end

    it 'names the methods of a top-level `class << self` as singleton methods of main' do
      nodes = resolve("class << self\n  def hook\n  end\nend\ndefine_singleton_method(:dynamic) { 1 }\n")
      expect(nodes.map(&:name)).to(eq(['main', 'main.hook', 'main.dynamic']))
    end
  end
end
