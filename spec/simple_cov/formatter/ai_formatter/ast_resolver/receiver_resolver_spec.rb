# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

RSpec.describe(SimpleCov::Formatter::AIFormatter::ASTResolver::ReceiverResolver) do
  def node(type, *children)
    Parser::AST::Node.new(type, children)
  end

  describe '.singleton_class_name' do
    it 'names a variable receiver by its name, the first child of the node' do
      expect(
        [
          described_class.singleton_class_name(node(:lvar, :target, :extra)),
          described_class.singleton_class_name(node(:ivar, :@registry))
        ]
      ).to(eq(%w[target @registry]))
    end

    it 'names a constant receiver by its full path' do
      const = node(:const, node(:const, nil, :Outer), :Inner)
      expect(described_class.singleton_class_name(const)).to(eq('Outer::Inner'))
    end

    it 'names no other receiver' do
      expect(described_class.singleton_class_name(node(:send, nil, :target))).to(be_nil)
    end
  end

  describe '.rooted?' do
    it 'holds for the top-level scope itself and for a constant path that starts there' do
      rooted_path = node(:const, node(:const, node(:cbase), :Outer), :Inner)
      expect([described_class.rooted?(node(:cbase)), described_class.rooted?(rooted_path)]).to(eq([true, true]))
    end

    it 'does not hold for a relative path, a path on another expression or no scope at all' do
      relative_path = node(:const, node(:const, nil, :Outer), :Inner)
      expression_path = node(:const, node(:send, nil, :registry), :Inner)
      scopes = [relative_path, expression_path, node(:send, node(:cbase), :call), nil]
      expect(scopes.map { |scope| described_class.rooted?(scope) }).to(eq([false, false, false, false]))
    end
  end

  describe '.singleton_method_receiver' do
    it 'is the receiver itself when it is a constant path or a variable' do
      receivers = [node(:const, nil, :Other), node(:lvar, :obj), node(:ivar, :@registry)]
      expect(receivers.map { |receiver| described_class.singleton_method_receiver(receiver, 'A') })
        .to(eq(%w[Other obj @registry]))
    end

    it 'is the enclosing context for self and for any other receiver expression' do
      receivers = [node(:self), node(:send, nil, :target)]
      expect(receivers.map { |receiver| described_class.singleton_method_receiver(receiver, 'A') }).to(eq(%w[A A]))
    end
  end
end
