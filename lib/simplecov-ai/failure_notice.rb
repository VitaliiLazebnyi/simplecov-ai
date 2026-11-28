# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

require 'time'

module SimpleCov
  module Formatter
    class AIFormatter
      # What the formatter says when the digest could not be generated or delivered. The error
      # is never raised (SimpleCov runs its formatters from an at_exit hook, where an exception
      # turns a passing test run into a failed one), so two things have to make it impossible to
      # miss: the STDERR message, which carries what a bug report needs to locate the fault, and
      # the stub written in place of the report, so that the digest of an earlier run is never
      # left on disk to be read as the outcome of this one.
      module FailureNotice
        extend T::Sig

        # The first line of the STDERR message, naming the error.
        SUMMARY = 'AI coverage digest could not be generated (%<error_class>s: %<message>s)'
        private_constant(:SUMMARY)
        # How many backtrace frames the STDERR message lists. The frames nearest the fault come
        # first, and a stack overflow has thousands of them.
        BACKTRACE_LIMIT = 30
        private_constant(:BACKTRACE_LIMIT)
        # The line that stands in for the frames beyond {BACKTRACE_LIMIT}.
        OMITTED_FRAMES = '... %<count>d more frame(s)'
        private_constant(:OMITTED_FRAMES)
        # The indentation of every backtrace line below the summary.
        FRAME_INDENT = '  '
        private_constant(:FRAME_INDENT)
        # The report written in place of a digest that could not be generated.
        STUB = "# AI Coverage Digest\n" \
          "**Status:** ERROR\n" \
          "**Generated At:** %<time>s (Local Timezone)\n\n" \
          '**ERROR:** The coverage digest could not be generated for this run; the cause is on the STDERR of ' \
          'the test run. This file reports no coverage: it replaces the digest of any earlier run, which is ' \
          "out of date.\n"
        private_constant(:STUB)

        # @param error [Object] What was rescued: an Exception, or on JRuby the Java error of a
        #   JVM stack overflow ({StackOverflow}), which is no Ruby Exception and is described by
        #   its class and text alone.
        # @return [String] The STDERR message: the error's class and message on the first line,
        #   then its backtrace, one indented frame per line, cut after {BACKTRACE_LIMIT} frames.
        sig { params(error: Object).returns(String) }
        def self.message(error)
          case error
          when Exception then describe(error, error.message, error.backtrace.to_a)
          else describe(error, error.to_s, [])
          end
        end

        # @return [String] The report that replaces a digest that could not be generated: the
        #   usual title, an `ERROR` status, the time and a notice, and no coverage figure.
        sig { returns(String) }
        def self.stub
          Kernel.format(STUB, time: Time.now.iso8601)
        end

        # @param error [Object] What was rescued.
        # @param message [String] Its message.
        # @param backtrace [Array<String>] Its backtrace, nearest frame first.
        # @return [String] The summary line followed by the listed backtrace.
        sig { params(error: Object, message: String, backtrace: T::Array[String]).returns(String) }
        def self.describe(error, message, backtrace)
          summary = Kernel.format(SUMMARY, error_class: error.class, message: message)
          [summary, *listed(backtrace).map { |frame| "#{FRAME_INDENT}#{frame}" }].join("\n")
        end

        # @param backtrace [Array<String>] A backtrace, nearest frame first.
        # @return [Array<String>] Its first {BACKTRACE_LIMIT} frames, followed by the
        #   {OMITTED_FRAMES} line when there are more.
        sig { params(backtrace: T::Array[String]).returns(T::Array[String]) }
        def self.listed(backtrace)
          shown = backtrace.first(BACKTRACE_LIMIT)
          omitted = backtrace.size - shown.size
          omitted.positive? ? shown + [Kernel.format(OMITTED_FRAMES, count: omitted)] : shown
        end

        private_class_method :describe, :listed
      end
    end
  end
end
