# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

RSpec.describe(SimpleCov::Formatter::AIFormatter::StackOverflow) do
  describe '.errors' do
    # JRuby's proxy of java.lang.StackOverflowError (which is not a Ruby Exception subclass), or
    # on the other engines, which have no Java namespace, a stand-in of the same name.
    let(:java_error) do
      if defined?(JRUBY_VERSION)
        Java::JavaLang::StackOverflowError
      else
        stub_const('Java::JavaLang::StackOverflowError', Class.new)
      end
    end
    let(:jruby_errors) { [SystemStackError, java_error] }

    it 'is SystemStackError alone on MRI and TruffleRuby, which define no Java namespace' do
      expect(%w[ruby truffleruby].map { |engine| described_class.errors(engine) })
        .to(eq([[SystemStackError], [SystemStackError]]))
    end

    it 'adds the Java error on JRuby, where a JVM stack overflow is not a SystemStackError' do
      expected = jruby_errors
      expect(described_class.errors('jruby')).to(eq(expected))
    end

    it 'defaults to the running engine' do
      expected = jruby_errors
      stub_const('RUBY_ENGINE', 'jruby')
      expect(described_class.errors).to(eq(expected))
    end
  end

  describe 'ERRORS' do
    it 'holds the errors of the running engine, frozen' do
      expect(described_class::ERRORS).to(eq(described_class.errors).and(be_frozen))
    end

    # The engine's own behaviour, not a stand-in: unbounded recursion is contained by a rescue
    # of ERRORS on every engine (on JRuby a rescue of SystemStackError alone is not enough).
    it 'contains a real stack overflow on the running engine' do
      dive = ->(depth) { dive.call(depth + 1) + 1 }
      overflow =
        begin
          dive.call(0)
        rescue *described_class::ERRORS => error
          error.class
        end
      expect(described_class::ERRORS).to(include(overflow))
    end
  end
end
