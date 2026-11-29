# typed: strict

# Declarations for the type checker only; nothing here exists at runtime.
module SimpleCov
  module Formatter
    class AIFormatter
      class ASTResolver
        # Only ever extended onto a `parser` builder (see ParserBackend.parse), whose private
        # token readers it calls.
        module LenientLiterals
          extend T::Helpers

          requires_ancestor { Parser::Builders::Default }
        end
      end
    end
  end
end

# Ruby >= 3.2 (and TruffleRuby); the suite asks for it only where `Coverage` responds to it.
module Coverage
  sig { params(mode: Symbol).returns(T::Boolean) }
  def self.supported?(mode); end
end

# JRuby's proxy of java.lang.StackOverflowError, which lib/simplecov-ai/stack_overflow.rb
# references on JRuby only (no other engine defines the Java namespace).
module Java
  module JavaLang
    class StackOverflowError; end
  end
end
