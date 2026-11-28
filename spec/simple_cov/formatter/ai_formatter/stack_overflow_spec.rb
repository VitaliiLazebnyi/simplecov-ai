# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

RSpec.describe(SimpleCov::Formatter::AIFormatter::StackOverflow) do
  describe '.errors' do
    # JRuby's proxy of java.lang.StackOverflowError is not a Ruby Exception subclass; a
    # stand-in of the same name takes its place on the other engines.
    let(:java_error) { Class.new }

    it 'is SystemStackError alone on MRI and TruffleRuby, which define no Java namespace' do
      expect(%w[ruby truffleruby].map { |engine| described_class.errors(engine) })
        .to(eq([[SystemStackError], [SystemStackError]]))
    end

    it 'adds the Java error on JRuby, where a JVM stack overflow is not a SystemStackError' do
      stub_const('Java::JavaLang::StackOverflowError', java_error)
      expect(described_class.errors('jruby')).to(eq([SystemStackError, java_error]))
    end

    it 'defaults to the running engine' do
      expect(described_class.errors).to(eq(described_class.errors(RUBY_ENGINE)))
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
