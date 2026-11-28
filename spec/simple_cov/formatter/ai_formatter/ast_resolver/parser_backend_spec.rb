# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

# The test bundle always provides Prism >= 1.9 (a development dependency in gemfiles/test.gemfile),
# so the translation layer is loaded eagerly here and the examples can drive both backends on
# every Ruby, stubbing versions and constants to reach each fallback. The dependency-floor bundle
# (gemfiles/minimum.gemfile) is the exception: Prism's translation layer ends the process when it
# is required beside a `parser` gem older than 3.3.7.2, and that gem ships no grammar newer than
# Ruby 3.3. The examples that need the real translation layer or `Parser::Ruby34` are therefore
# limited to a current `parser` gem (`if: ParserGem::CURRENT`); the ones that reach the same code
# with a stubbed translation layer run on every bundle.
module ParserGem
  CURRENT = Gem::Requirement.new('>= 3.3.7.2').satisfied_by?(Gem::Version.new(Parser::VERSION))
  public_constant(:CURRENT)
end

require 'prism'
require 'prism/translation/parser' if ParserGem::CURRENT

RSpec.describe(SimpleCov::Formatter::AIFormatter::ASTResolver::ParserBackend) do
  describe '.select_grammar' do
    it 'prefers the version-specific Prism grammar of each Ruby it knows', if: ParserGem::CURRENT do
      grammars = %w[3.3.12 3.4.10 4.0.6 4.1.0].map { |ruby| described_class.select_grammar(ruby_version: ruby) }
      translation = Prism::Translation
      expected = [translation::Parser33, translation::Parser34, translation::Parser40, translation::Parser41]
      expect(grammars).to(eq(expected))
    end

    it 'falls back to the base Prism grammar for a Ruby newer than any Prism knows', if: ParserGem::CURRENT do
      expect(described_class.select_grammar(ruby_version: '9.9.9')).to(eq(Prism::Translation::Parser))
    end

    it 'compares versions numerically, not as text', if: ParserGem::CURRENT do
      expect(
        [
          described_class.select_grammar(ruby_version: '10.0.0'),
          described_class.select_grammar(ruby_version: '3.4.10', parser_version: '10.0')
        ]
      )
        .to(eq([Prism::Translation::Parser, Prism::Translation::Parser34]))
    end

    it 'falls back to the base Prism grammar when an older Prism lacks the version class', if: ParserGem::CURRENT do
      hide_const('Prism::Translation::Parser40')
      hide_const('Prism::Translation::Parser41')
      grammars = %w[4.0.6 4.1.0].map { |ruby| described_class.select_grammar(ruby_version: ruby) }
      expect(grammars).to(eq([Prism::Translation::Parser, Prism::Translation::Parser]))
    end

    it 'uses the exact parser gem grammar for Rubies older than the oldest Prism grammar' do
      grammars = %w[2.7.8 3.0.7 3.1.7 3.2.9].map { |ruby| described_class.select_grammar(ruby_version: ruby) }
      expect(grammars).to(eq([Parser::Ruby27, Parser::Ruby30, Parser::Ruby31, Parser::Ruby32]))
    end

    it 'selects the grammar of the running Ruby and installed parser gem by default' do
      expect(described_class.select_grammar).to(eq(described_class::GRAMMAR))
    end

    it 'treats a parser gem version with fewer segments than the floor as below it', if: ParserGem::CURRENT do
      expect(described_class.select_grammar(ruby_version: '3.4.10', parser_version: '3.3')).to(eq(Parser::Ruby34))
    end

    it 'treats a Prism version with fewer segments than the floor as equal when the rest is zero',
      if: ParserGem::CURRENT do
      stub_const('Prism::VERSION', '1.2')
      expect(described_class.select_grammar(ruby_version: '3.4.10')).to(eq(Prism::Translation::Parser34))
    end

    it 'uses the exact parser gem grammar when the parser gem is too old for Prism translation',
      if: ParserGem::CURRENT do
      grammars =
        %w[3.3.12 3.4.10].map do |ruby|
          described_class.select_grammar(ruby_version: ruby, parser_version: '3.1.0')
        end
      expect(grammars).to(eq([Parser::Ruby33, Parser::Ruby34]))
    end

    it 'uses the exact parser gem grammar when the installed Prism predates the translation layer',
      if: ParserGem::CURRENT do
      stub_const('Prism::VERSION', '0.19.0')
      expect(described_class.select_grammar(ruby_version: '3.4.10')).to(eq(Parser::Ruby34))
    end

    # The same selection driven with a stand-in for the translation layer, so it is also exercised
    # by a bundle whose `parser` gem cannot load the real one (gemfiles/minimum.gemfile). The
    # whole `Prism::Translation` namespace is replaced: naming one of its constants would autoload
    # the real layer.
    context 'with a stubbed Prism translation layer' do
      let(:base_grammar)     { Class.new(Parser::Base)                                                   }
      let(:version_grammars) { Array.new(4) { Class.new(Parser::Base) }                                  }
      let(:translation)      { Module.new.tap { |namespace| namespace.const_set(:Parser, base_grammar) } }

      def select_for(ruby_version)
        described_class.select_grammar(ruby_version: ruby_version, parser_version: '3.3.8')
      end

      before do
        allow(described_class).to(receive(:require).and_call_original)
        allow(described_class).to(receive(:require).with('prism/translation/parser').and_return(true))
        stub_const('Prism::Translation', translation)
      end

      it 'selects the version-specific grammar of each Ruby and the base grammar past the newest' do
        %i[Parser33 Parser34 Parser40 Parser41].zip(version_grammars) do |name, grammar|
          translation.const_set(name, grammar)
        end
        grammars = %w[3.3.12 3.4.10 4.0.6 4.1.0 9.9.9].map { |ruby| select_for(ruby) }
        expect(grammars).to(eq([*version_grammars, base_grammar]))
      end

      it 'selects the base grammar when the installed Prism lacks the version class' do
        expect(%w[4.0.6 4.1.0].map { |ruby| select_for(ruby) }).to(eq([base_grammar, base_grammar]))
      end

      it 'uses the parser gem grammar when the installed Prism predates the translation layer' do
        stub_const('Prism::VERSION', '0.19.0')
        expect(select_for('3.3.12')).to(eq(Parser::Ruby33))
      end

      it 'uses the parser gem grammar when Prism cannot be required at all' do
        allow(described_class).to(receive(:require).with('prism').and_raise(LoadError))
        expect(select_for('3.3.12')).to(eq(Parser::Ruby33))
      end

      it 'never loads the translation layer beside a parser gem older than it supports' do
        described_class.select_grammar(ruby_version: '3.3.12', parser_version: '3.3.7')
        expect(described_class).not_to(have_received(:require).with('prism/translation/parser'))
      end
    end

    it 'uses the exact parser gem grammar when Prism cannot be required at all' do
      allow(described_class).to(receive(:require).and_call_original)
      allow(described_class).to(receive(:require).with('prism').and_raise(LoadError))
      expect(described_class.select_grammar(ruby_version: '3.3.12')).to(eq(Parser::Ruby33))
    end

    it 'uses the newest parser gem grammar for a Ruby newer than any the parser gem ships', if: ParserGem::CURRENT do
      expect(described_class.select_grammar(ruby_version: '4.0.6', parser_version: '3.1.0')).to(eq(Parser::Ruby34))
    end

    # Stubbed, so it also runs beside a `parser` gem that predates the Ruby 3.4 grammar.
    it 'uses the Ruby 3.4 grammar of a parser gem that ships one' do
      ruby34 = Class.new(Parser::Base)
      allow(described_class).to(receive(:require).and_call_original)
      allow(described_class).to(receive(:require).with('parser/ruby34').and_return(true))
      stub_const('Parser::Ruby34', ruby34)
      expect(described_class.select_grammar(ruby_version: '3.4.10', parser_version: '3.1.0')).to(eq(ruby34))
    end

    it 'falls back to the next older grammar when a grammar file is missing from the installed parser gem' do
      allow(described_class).to(receive(:require).and_call_original)
      allow(described_class).to(receive(:require).with('parser/ruby34').and_raise(LoadError))
      expect(described_class.select_grammar(ruby_version: '3.4.10', parser_version: '3.1.0')).to(eq(Parser::Ruby33))
    end

    it 'raises LoadError for a Ruby older than every grammar the parser gem ships' do
      expect { described_class.select_grammar(ruby_version: '2.6.10', parser_version: '3.1.0') }
        .to(raise_error(LoadError, 'the parser gem ships no grammar for Ruby 2.6.10'))
    end

    it 'raises LoadError when no grammar for the Ruby can be loaded' do
      allow(described_class).to(receive(:require).and_raise(LoadError))
      expect { described_class.select_grammar(ruby_version: '3.0.7', parser_version: '3.1.0') }
        .to(raise_error(LoadError, 'the parser gem ships no grammar for Ruby 3.0.7'))
    end

    it 'loads the parser gem grammar it selects' do
      allow(described_class).to(receive(:require).and_call_original)
      described_class.select_grammar(ruby_version: '3.1.7')
      expect(described_class).to(have_received(:require).with('parser/ruby31'))
    end

    it 'loads Prism and its translation layer before selecting a Prism grammar', if: ParserGem::CURRENT do
      features = []
      allow(described_class).to(receive(:require).and_wrap_original) do |original, feature|
        features << feature
        original.call(feature)
      end
      described_class.select_grammar(ruby_version: '3.4.10')
      expect(features).to(eq(%w[prism prism/translation/parser]))
    end

    it 'prints nothing while selecting a grammar for a Ruby the parser gem has no exact grammar for' do
      expect { described_class.select_grammar(ruby_version: '9.9.9', parser_version: '3.1.0') }
        .not_to(output.to_stderr)
    end
  end

  describe '.parse' do
    def buffer_for(source)
      Parser::Source::Buffer.new('(spec)', source: source)
    end

    it 'returns nil for an empty buffer' do
      expect(described_class.parse(buffer_for(''))).to(be_nil)
    end

    it 'returns the root AST node of a parsable buffer' do
      expect(described_class.parse(buffer_for("def solo\nend\n")).type).to(eq(:def))
    end

    it 'raises Parser::SyntaxError for a buffer that is not Ruby' do
      expect { described_class.parse(buffer_for('class')) }
        .to(raise_error(Parser::SyntaxError))
    end

    it 'accepts string literals whose escapes are invalid in UTF-8, as MRI does' do
      expect(described_class.parse(buffer_for("\"\\xf0-\\xff\"\n")).type).to(eq(:str))
    end

    it 'prints nothing for code the grammar merely warns about' do
      expect { described_class.parse(buffer_for("def ambiguous\n  puts -1\nend\n")) }
        .not_to(output.to_stderr)
    end

    it 'selects a Parser::Base grammar for the running Ruby at load time' do
      expect(described_class::GRAMMAR).to(be < Parser::Base)
    end
  end
end
