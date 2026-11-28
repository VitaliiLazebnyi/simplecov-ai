# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

module SimpleCov
  module Formatter
    class AIFormatter
      # The errors a stack overflow surfaces as. MRI and TruffleRuby raise `SystemStackError`
      # wherever the stack runs out. JRuby raises it for an overflow it detects itself, but an
      # overflow of the JVM stack in code it interprets or compiles (the pure-Ruby
      # deserializer of Prism, for one) reaches Ruby as the Java error
      # `java.lang.StackOverflowError`, which no `SystemStackError` or `StandardError` rescue
      # contains. A rescue lists {ERRORS} to contain both on every engine.
      module StackOverflow
        extend T::Sig

        # The overflow errors an engine raises besides `SystemStackError`, by engine, each behind
        # a block that is only called on that engine: JRuby's proxy class of
        # `java.lang.StackOverflowError` (which is no Ruby `Exception` subclass) lives in the
        # `Java` namespace, which no other engine defines.
        ENGINE_ERRORS = T.let(
          { 'jruby' => -> { [::Java::JavaLang::StackOverflowError] } }.freeze,
          T::Hash[String, T.proc.returns(T::Array[T.class_of(Object)])]
        )
        private_constant(:ENGINE_ERRORS)

        # @param engine [String] The Ruby engine (`RUBY_ENGINE`).
        # @return [Array<Class>] Every class a stack overflow can be raised as on that engine.
        sig { params(engine: String).returns(T::Array[T.class_of(Object)]) }
        def self.errors(engine = RUBY_ENGINE)
          [SystemStackError] + ENGINE_ERRORS[engine]&.call.to_a
        end

        # Every class a stack overflow can be raised as on the running engine.
        ERRORS = T.let(errors.freeze, T::Array[T.class_of(Object)])
        public_constant(:ERRORS)
      end
    end
  end
end
