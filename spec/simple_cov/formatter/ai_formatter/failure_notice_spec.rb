# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

RSpec.describe(SimpleCov::Formatter::AIFormatter::FailureNotice) do
  describe '.message' do
    def frames(count)
      Array.new(count) { |index| "lib/deep.rb:#{index + 1}:in 'walk'" }
    end

    def error_with(backtrace, error_class = SystemStackError, message = 'stack level too deep')
      error_class.new(message).tap { |error| error.set_backtrace(backtrace) }
    end

    it 'names the error on the first line and lists its backtrace below, one indented frame per line' do
      error = error_with(frames(2), NoMethodError, "undefined method 'render'")
      expect(described_class.message(error)).to(eq(<<~TEXT.chomp))
        AI coverage digest could not be generated (NoMethodError: undefined method 'render')
          lib/deep.rb:1:in 'walk'
          lib/deep.rb:2:in 'walk'
      TEXT
    end

    it 'is the first line alone for an error that was never raised and has no backtrace' do
      expect(described_class.message(IOError.new('closed stream')))
        .to(eq('AI coverage digest could not be generated (IOError: closed stream)'))
    end

    it 'lists a backtrace of exactly 30 frames in full' do
      lines = described_class.message(error_with(frames(30))).lines(chomp: true)
      expect(lines.drop(1)).to(eq(frames(30).map { |frame| "  #{frame}" }))
    end

    it 'cuts a longer backtrace after its first 30 frames and counts the rest' do
      lines = described_class.message(error_with(frames(32))).lines(chomp: true)
      expect(lines.drop(1)).to(eq(frames(30).map { |frame| "  #{frame}" } + ['  ... 2 more frame(s)']))
    end

    # JRuby raises a JVM stack overflow as its proxy of java.lang.StackOverflowError, which is no
    # Ruby Exception: such an object is described by its class and its text. (A Symbol stands in
    # for it: no Exception either, and no String, which the message has to be made into.)
    it 'describes an error that is no Ruby Exception by its class and text, without a backtrace' do
      expect(described_class.message(:'java.lang.StackOverflowError'))
        .to(eq('AI coverage digest could not be generated (Symbol: java.lang.StackOverflowError)'))
    end
  end

  describe '.stub' do
    before { freeze_time }

    it 'is a report that carries the title, an ERROR status, the time and a notice, and no coverage figure' do
      expect(described_class.stub).to(eq(expected_failure_notice))
    end
  end
end
