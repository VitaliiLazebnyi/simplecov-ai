# Copyright (c) 2026 Vitalii Lazebnyi
# typed: false
# frozen_string_literal: true

require 'spec_helper'

require 'open3'
require 'rbconfig'
require 'tmpdir'

# The gemspec is evaluated by every process that reads it - Bundler for a `git:` or `path:`
# dependency, Dependabot, `Gem::Specification.load` - not only by `gem build` here, so it has to
# describe the gem and change nothing else in the process. It is evaluated in a child process:
# this one may have evaluated it already (Bundler does), and its coverage is not the suite's.
module GemspecAudit
  ROOT = File.expand_path('../..', __dir__)
  public_constant(:ROOT)
  GEMSPEC_PATH = File.join(ROOT, 'simplecov-ai.gemspec')
  public_constant(:GEMSPEC_PATH)
  RELEASE_WORKFLOW_PATH = File.join(ROOT, '.github', 'workflows', 'release.yml')
  public_constant(:RELEASE_WORKFLOW_PATH)
  # Without Bundler: RubyGems >= 3.6 loads the file BUNDLER_SETUP names, as RUBYOPT does for
  # older ones, and with BUNDLE_GEMFILE unset that would set up the default Gemfile, whose
  # development tooling a job running on another gemfile has not installed.
  BARE_ENVIRONMENT = { 'SIMPLECOV_AI_SIGN' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil, 'BUNDLER_SETUP' => nil }
    .freeze
  public_constant(:BARE_ENVIRONMENT)
  # The bundle CI proves the dependency floors with.
  MINIMUM_GEMFILE_PATH = File.join(ROOT, 'gemfiles', 'minimum.gemfile')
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
    output, _status = Open3.capture2e(BARE_ENVIRONMENT, RbConfig.ruby, '-e', PROBE, GEMSPEC_PATH)
    output
  end

  # The command the release job prints the version with (`ruby -r <file> -e '<code>'`), as
  # the workflow writes it.
  #
  # @return [Array<String>] The file it requires and the code it runs.
  def self.release_version_command
    File.read(RELEASE_WORKFLOW_PATH).match(/\$\(ruby -r (\S+) -e '([^']+)'\)/).captures
  end

  # Runs that command where the release job runs it: in the checkout, with the job's RUBYOPT and
  # no installed gem to load (the job never runs `bundle install`), so only Ruby itself and its
  # default gems can be required.
  #
  # @param gem_home [String] An empty directory.
  # @return [String] What the command prints, errors included.
  def self.release_version(gem_home)
    required, code = release_version_command
    rubyopt = "-W:deprecated -w -r#{File.join(ROOT, 'script', 'upstream_warnings.rb')}"
    environment = BARE_ENVIRONMENT.merge('GEM_HOME' => gem_home, 'GEM_PATH' => gem_home, 'RUBYOPT' => rubyopt)
    output, _status = Open3.capture2e(environment, RbConfig.ruby, '-r', required, '-e', code, chdir: ROOT)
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

  # The release job validates the tag before anything is installed: a version file that requires
  # a gem (sorbet-runtime, once) fails there with a LoadError and no release can be cut.
  it 'prints the version with the command of the release job on a Ruby without any installed gem' do
    Dir.mktmpdir('simplecov-ai-bare') do |gem_home|
      expect(described_class.release_version(gem_home)).to(eq("#{SimpleCov::Formatter::AIFormatter::VERSION}\n"))
    end
  end

  # A floor nothing installs is a guess: `parser >= 3.1.0` and `sorbet-runtime >= 0.5` both
  # resolved to releases the gem could not run with.
  it 'declares exactly the dependency floors the minimum bundle pins and CI runs the suite on' do
    expect(described_class.pinned_floors)
      .to(eq(described_class.declared_floors).and(have_attributes(keys: %w[parser simplecov sorbet-runtime])))
  end
end
