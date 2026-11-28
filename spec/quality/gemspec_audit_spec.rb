# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'open3'
require 'rbconfig'

# The gemspec is evaluated by every process that reads it - Bundler for a `git:` or `path:`
# dependency, Dependabot, `Gem::Specification.load` - not only by `gem build` here, so it has to
# describe the gem and change nothing else in the process. It is evaluated in a child process:
# this one may have evaluated it already (Bundler does), and its coverage is not the suite's.
module GemspecAudit
  GEMSPEC_PATH = File.expand_path('../../simplecov-ai.gemspec', __dir__)
  public_constant(:GEMSPEC_PATH)
  # The bundle CI proves the dependency floors with.
  MINIMUM_GEMFILE_PATH = File.expand_path('../../gemfiles/minimum.gemfile', __dir__)
  public_constant(:MINIMUM_GEMFILE_PATH)
  # Loads the gemspec, then prints the signature it asks for and whether RubyGems' default
  # signing key or certificate lookup is now defined by a gemspec.
  PROBE = <<~RUBY
    specification = Gem::Specification.load(ARGV.fetch(0))
    lookup_files = %i[default_key_path default_cert_path].map { |lookup| Gem.method(lookup).source_location.first }
    redefined = lookup_files.any? { |lookup_file| lookup_file.end_with?('.gemspec') }
    puts([specification.signing_key.inspect, specification.cert_chain.inspect, redefined].join(' '))
  RUBY
  public_constant(:PROBE)

  # @return [String] What {PROBE} prints for an unsigned build, the one every process but the
  #   release workflow evaluates.
  def self.probe
    # Without Bundler: RubyGems >= 3.6 loads the file BUNDLER_SETUP names, as RUBYOPT does for
    # older ones, and with BUNDLE_GEMFILE unset that would set up the default Gemfile, whose
    # development tooling a job running on another gemfile has not installed.
    environment = { 'SIMPLECOV_AI_SIGN' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil, 'BUNDLER_SETUP' => nil }
    output, _status = Open3.capture2e(environment, RbConfig.ruby, '-e', PROBE, GEMSPEC_PATH)
    output
  end

  # @return [Hash{String => String}] The lowest version the gemspec allows of each runtime
  #   dependency, read from its text: this process may run on a bundle resolved from an
  #   earlier state of the gemspec.
  def self.declared_floors
    File.read(GEMSPEC_PATH).scan(/^\s*spec\.add_dependency\('([^']+)', '>= ([^']+)'/).to_h
  end

  # @return [Hash{String => String}] The exact version gemfiles/minimum.gemfile pins of each gem.
  def self.pinned_floors
    File.read(MINIMUM_GEMFILE_PATH).scan(/^gem '([^']+)', '(\d[^']*)'$/).to_h
  end
end

RSpec.describe(GemspecAudit) do
  it 'asks for no signature and leaves the signing lookups of RubyGems alone when it is evaluated' do
    expect(described_class.probe).to(eq("nil [] false\n"))
  end

  # A floor nothing installs is a guess: `parser >= 3.1.0` and `sorbet-runtime >= 0.5` both
  # resolved to releases the gem could not run with.
  it 'declares exactly the dependency floors the minimum bundle pins and CI runs the suite on' do
    expect(described_class.pinned_floors)
      .to(eq(described_class.declared_floors).and(have_attributes(keys: %w[parser simplecov sorbet-runtime])))
  end
end
