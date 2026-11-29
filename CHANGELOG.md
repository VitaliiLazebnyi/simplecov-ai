# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- **`sorbet-runtime` 0.6.** The runtime dependency now accepts `sorbet-runtime >= 0.5, < 0.7`.
- **Parser fallback without global state.** On a Ruby for which neither Prism nor the `parser` gem
  has an exact grammar, the newest `parser/rubyXY` grammar not newer than the running Ruby is
  loaded directly. Previously `parser/current` was required with `$VERBOSE` set to `nil` for the
  whole process, which muted every other thread's warnings for that moment. On a Ruby older than
  every grammar (none of which the gem supports) selection now raises `LoadError`.
- **`Configuration#report_destination`.** The absolute path the report is written to is
  available from the configuration.
- **Verified against SimpleCov 1.2 and 1.3** in addition to 0.18–1.1.
- **Explicit constant visibility.** Every constant declares its visibility. The documented ones
  (`VERSION`, the `Configuration::DEFAULT_*` defaults and `Configuration::VALID_GRANULARITIES`,
  `Constants::PERFECT_COVERAGE_PERCENT`, the report templates) stay public; the implementation
  details of the resolver and the report builder are now `private_constant`.
- **Dependency floors that hold.** The runtime dependencies now start at the lowest releases the
  gem works with: `parser >= 3.2.2.3` (the first release that declares `racc`; an older one fails
  at `require 'parser'` under Bundler on Ruby >= 3.3) and `sorbet-runtime >= 0.5.10499` (releases
  before `0.5.5845` fail to load on Ruby >= 3.0 or reject the gem's own signatures, and up to
  `0.5.10488` every one prints warnings of its own under `ruby -w`: thousands of "instance
  variable not initialized" lines per run on Ruby 2.7, redefined `T::Struct` serializers on every
  Ruby). The previous floors, `parser >= 3.1.0` and `sorbet-runtime >= 0.5`, could be resolved but
  not run. `simplecov` now
  starts at `0.18.3` instead of `0.18`: `0.18.0`–`0.18.2` return a source as raw bytes, so a file
  with a non-UTF-8 `# encoding:` comment could not be reported. CI runs the suite on a bundle
  pinned to the three floors (`gemfiles/minimum.gemfile`) on Ruby 2.7, 3.3 and 4.0.
- **Ruby 3.0 and 3.1 are tested.** Both were inside the supported range but in no CI job; the
  suite now runs on them as well.
- **`def obj.name` is named after `obj`.** A singleton method defined on a local or instance
  variable is reported as `obj.name` / `@ivar.name`, like the methods of `class << obj`; it used
  to be attributed to the enclosing class (`Holder.name`).
- **The gemspec has no side effects.** Evaluating it no longer redefines
  `Gem.default_key_path` / `Gem.default_cert_path` for the whole process (Bundler evaluates it for
  a `git:` or `path:` dependency), and `openssl` is only required for a signed build. `rake build`
  keeps an unsigned build unsigned on a machine with a `~/.gem` signing key by running `gem build`
  with an empty home directory.

### Fixed

- **A deeply nested expression no longer fails a passing test run.** A file holding an expression
  nested deeper than the stack allows (a generated `a + b + c ...` chain of a few thousand terms)
  raised `SystemStackError` (on JRuby `java.lang.StackOverflowError`) out of SimpleCov's `at_exit`
  hook: the run exited 1 and no report was written. The resolver's own walk of the syntax tree no
  longer recurses, so such a file is resolved like any other when the parser gets through it (the
  `parser` gem's grammars do); where the parser itself overflows the stack (Prism's translation
  layer), the file is listed with its raw line numbers under the `AST Parsing Failed` notice.
- **No other failure of the report fails a passing test run, and none goes unnoticed.** An error
  nothing else contained is printed on STDERR as
  `AI coverage digest could not be generated (<error class>: <message>)` with its backtrace
  instead of being raised, and the report file is replaced by a notice with `**Status:** ERROR`,
  so the digest of an earlier run is not left on disk to be read as the current one.
- **One oversized node no longer empties the report.** When the first node of the lowest-coverage
  file was larger than `max_file_size_kb` (a never-loaded file whose code sits in one block or
  method), nothing at all was listed and the truncation notice pointed at deficits "above" that
  were not there. A node that does not fit is now cut to its heading and the deficits that fit,
  closed by `**Truncated:** N more item(s) of this node omitted (size limit).` (Only when not even
  the file heading and the node heading fit, with a path of several hundred bytes in a budget of 1 to
  3 kB, is nothing listed.)
- **Line endings can no longer break out of a code span.** A newline in a
  `define_method("...")` name or in a file name, or a bare carriage return in a source line, ended
  the list item and let the rest be read as Markdown blocks (a heading, a task item). Every run of
  line feeds and carriage returns inside a quoted value is now shown as one space, and so are the
  other line breaks of Unicode (vertical tab, form feed, U+0085, U+2028, U+2029).
- **Branch snippets of non-UTF-8 sources.** Ruby records branch columns as byte offsets into the
  stored file, so in a file with another `# encoding:` every non-ASCII character before a branch
  shifted the quoted arm (`s : :no` instead of `:no_way`). A branch on a line whose stored bytes
  differ from the UTF-8 text now quotes its whole line.
- **Definitions rooted at the top level.** `class ::Foo`, `module ::Foo::Bar` and
  `::Foo = Struct.new do ... end` written inside a namespace are named `Foo`, not
  `Namespace::Foo`.

### Development

- The release job no longer installs the development bundle next to the signing key and the
  RubyGems OIDC token, refuses a tag whose commit is not on `main`, and can be re-run after a
  partial failure: a version already on RubyGems is neither pushed nor attested again (the
  published gem, verified against the provenance the first attempt attested, becomes the release
  asset) and an existing GitHub release is kept. `lib/simplecov-ai/version.rb` requires nothing,
  so the job can read the version before any gem is installed; a spec runs the job's command on a
  Ruby without gems.
- The strictest settings of every tool, on every file type: RuboCop with every cop of RuboCop and
  its plugins enabled (`EnabledByDefault`, plus `rubocop-yard`), each cop that stays off documented
  with what it contradicts; every Ruby command run with `-w -W:deprecated -W:performance`;
  markdownlint with every rule; yamllint in strict mode; ShellCheck with every optional check and
  shfmt; editorconfig-checker; lychee on every link and anchor; Harden-Runner blocking all
  unlisted egress in every job; a timeout on every job; the dependency review failing on any
  severity in any scope; Dependabot for the npm and pip tooling as well; build provenance
  attestations for released gems; and `script/check`, which runs every CI check locally.
- Every gate now runs with no exceptions: RuboCop with all plugins and no inline directives,
  Sorbet `typed: strong` in `lib/` with no `T.cast` / `T.must` / `T.untyped`, Reek with its
  default configuration, Flay, Flog, Debride, YARD at 100%, mutation testing with no ignore
  patterns and every mutant killed, no skipped examples, no warning anywhere in a run or a CI log,
  and every dependency at its newest release unless `script/outdated_holds.yml` documents why
  (see CONTRIBUTING.md).
- Dependencies updated to their newest releases (2026-11-07): `rubocop-md` 3.0 (Kramdown-based
  Markdown parsing), RuboCop 1.92.2, RSpec 3.13.7 / 3.13.6 / 3.13.9, Sorbet 0.6.13645, spoom
  1.8.13; `ruby/setup-ruby` 1.338.0, `github/codeql-action` 4.39.3, `crate-ci/typos` 1.52.0,
  zizmorcore/zizmor-action 0.8.1, Semgrep 1.184.0, JRuby 10.1.3.0 in CI and `jruby:10.1` for
  `rake check:jruby`.
- Dependencies updated to their newest releases (2026-11-29): Ruby 4.0.10 and 3.3.14 (the
  latter for mutation testing, with `parser` 3.3.14.0); RuboCop 1.93.0, `rubocop-ast` 1.54.0,
  `rubocop-rspec` 3.11.0, `rubocop-yard` 1.4.0, Sorbet 0.6.13729, spoom 1.8.14, YARD 0.9.46, kramdown
  2.6.1, flay 2.14.5, flog 4.10.0, Bundler 4.1.1; `step-security/harden-runner` 2.23.0,
  `ruby/setup-ruby` 1.345.0, `github/codeql-action` 4.39.5, `ossf/scorecard-action` 2.6.0,
  `actions/dependency-review-action` 5.0.1, `rubygems/configure-rubygems-credentials` 2.2.0,
  `crate-ci/typos` 1.52.2, Semgrep 1.187.0; rumdl 0.3.9, zizmor 1.33.1, PyYAML 6.0.4. The warning
  exemptions for kramdown and for YARD's Markdown helper are gone: their new releases no longer
  warn.
- The CI job names carry the patch release of their Ruby, and the ruleset of `main` requires
  checks by name, so the jobs behind a required name stay on that Ruby (3.3.13, 3.4.12 and 4.0.9
  in the test, Windows and SimpleCov jobs) as documented holds in `script/outdated_holds.yml`.
  `rake outdated` reads the ruleset and fails a hold as stale once its check is no longer
  required. It also checks the first and the last Ruby of a `ruby: [...]` matrix now, which its
  parsing used to drop.
- Stricter still, matching the strictest settings of the sibling repositories:
  `RSpec/AlignRightLetBrace` is on; Sorbet checks `spec/` as well, with `spec_helper.rb` and
  `spec/support/` at `strict`; Reek, Flay, Flog and debride check `script/`, the `Rakefile`, the
  gemspec and the Gemfiles as well as `lib/`, with Flog's threshold lowered to 20 and Flay's mass to
  20; Markdown is linted by rumdl with every markdownlint rule and rumdl's own (the npm tooling is
  gone); zizmor runs with the auditor persona and its online audits; Trivy scans the lockfiles for
  vulnerabilities of any severity and the tree for secrets; every gem, Action and pip package must
  reach OpenSSF Scorecard 3 or be allowed with a reason (`rake scorecard`); every Harden-Runner step
  drops telemetry and sudo; the release job blocks unlisted egress and refuses to publish an
  unsigned gem.

## [0.11.0] - 2026-08-29

### Fixed

- **SimpleCov 1.x compatibility.** Branch column enrichment no longer depends on the private
  `SimpleCov::SourceFile#restore_ruby_data_structure` helper removed in SimpleCov 1.0, and the
  file-level branch percentage uses the non-deprecated `covered_percent(:branch)` on
  SimpleCov >= 1.0, eliminating the per-run deprecation warning.
- Sub-line branch snippets (for example only the `:neg` arm of a ternary) survive SimpleCov's
  default result merging on 1.x: branch descriptors read back from `.resultset.json` are decoded
  with SimpleCov's own `SimpleCov::SourceFile::RubyDataParser` (the private
  `restore_ruby_data_structure` on 0.x), column offsets are matched by descriptor rather than by
  position and sliced by byte offset for multibyte source, and SimpleCov's `Branch` objects are
  never mutated.
- The report header no longer claims `100%` branch coverage when branch coverage was not
  enabled; it reports `N/A` instead, and the `Status` line accounts for every measured criterion
  so a report cannot show `PASSED` while listing deficits.
- Header percentages are floored to one decimal: a run at 99.96% reads `99.9%`, never `100.0%`
  beside a `FAILED` status.
- The bypass audit reports exactly what SimpleCov skipped, derived from SimpleCov's own skipped
  lines and branches instead of a second directive scan: `# :nocov:` pairs (including a custom
  `nocov_token`), inline `# simplecov:disable` comments and `# simplecov:disable line` /
  `# simplecov:disable branch` regions, while directives inside heredocs and directives the
  installed SimpleCov does not implement (`simplecov:disable` before 1.0) are not reported.
  Each entry quotes the directive comment itself as the reason, and an unmatched `# :nocov:`
  extends to the end of the file as it does in SimpleCov.
- Every resolved file starts with a `main` node (type `Root Script Scope`) spanning the whole
  file, so missed top-level lines and branches are reported under `main` instead of `Line N` /
  `Lines N-M` headings, and a bypass region wrapping only top-level code is listed instead of
  being dropped.
- Constant assignments without a block value (`MAJOR, MINOR = …`, `DEFAULT ||= …`) no longer
  crash AST resolution, which previously demoted the whole file to raw line numbers.
- More constructs resolve to precise names: `Module.new do … end` constants (`Mixin#helper`),
  `define_method` / `define_singleton_method` blocks with a literal name (`Klass#name`,
  `Klass.name`), numbered-parameter (`_1`) and Ruby 3.4 `it` blocks, and `class << obj` singleton
  classes opened on a local variable, instance variable or constant (`obj.name`, `@ivar.name`,
  `Foo::Bar.name`).
- Methods inside `class << self` are named as singleton methods; compact class definitions
  (`class Foo::Bar`) retain their namespace; foreign singleton receivers (`def String.x`) and
  nested `def`s are attributed correctly.
- Two same-named methods redefined in one file no longer merge into a single deficit group, and
  groups are ordered deterministically (start line, wider span first, then name).
- `max_file_size_kb` is a hard ceiling: the written file never exceeds it. Both the deficit and
  the bypass section stop at semantic-node granularity, and a single closing notice states how
  many deficit files and bypass files were omitted or cut short. Previously the limit was only
  checked after whole deficit files were written and the bypass section was not budgeted at all.
- The enclosing arm of an `elsif` chain (the `else` arm spanning the inner `elsif`) is quoted as
  its first source line followed by `...` instead of repeating every inner arm.
- Sources are read as bytes and decoded per their `# encoding:` magic comment or byte-order mark,
  so a Shift_JIS file resolves; string literals whose escapes are invalid in UTF-8
  (`"\xf0-\xff"`) are accepted as MRI accepts them; stray non-UTF-8 bytes in comments no longer
  discard the file's structure; report generation still never raises
  `Encoding::CompatibilityError`.
- Parser diagnostics never reach STDERR: the `parser/current is loading parser/rubyXY …` warning
  printed at load time is gone, and syntax warnings for the files being resolved are muted.
- The source of a file is read once, through the copy SimpleCov already loaded
  (`SourceFile#src`), instead of being re-read from disk for snippets and bypass reasons.
- Without an explicit `report_path` the digest is written to `ai_report.md` inside
  `SimpleCov.coverage_path`, so a custom `coverage_dir` is honoured. An explicit relative
  `report_path` still resolves against `SimpleCov.root`, independent of the working directory
  at exit.
- `output_to_console` echoes the full digest to STDOUT, matching the documented behaviour.
- Corrupt coverage data no longer aborts the report. When SimpleCov cannot decode a file's branch
  data (its `eval`-based decoder on SimpleCov < 1.0 raises `SyntaxError`, `RubyDataParser` on
  >= 1.0 raises `ArgumentError`), that file gets a single error entry, the header figures that
  depend on it read `N/A (coverage data could not be decoded)`, the status is `FAILED`, and every
  other file is reported normally.
- Runs on SimpleCov >= 1.0 that do not enable line coverage report
  `N/A (line coverage not enabled)` instead of failing.
- A `def` nested inside a method body within `class << self` is named as a singleton method
  (`Klass.name`), matching what Ruby defines.
- Whether a file has deficits is decided from SimpleCov's own missed lines, branches and methods
  rather than from rounded percentages.
- The bypass audit no longer reports a skipped region made only of comments and blank lines — a
  `# :nocov:` pair around a note, or a doc comment that quotes `# simplecov:disable`, which
  SimpleCov 1.x honours as an inline directive — since such a region excludes nothing from any
  figure. The gem's own source produced two such entries; a self-audit spec now loads every lib
  file through SimpleCov and fails on anything skipped.
- An unwritable `report_path` (a parent that is a regular file, a read-only or full disk) no
  longer aborts the test run from SimpleCov's `at_exit` hook: the formatter prints
  `AI coverage digest could not be written to <path> (<error>)` on STDERR, still echoes the
  digest when `output_to_console` is set, and never raises.
- Only the `SyntaxError` of SimpleCov < 1.0's `eval`-based decoder is contained as undecodable
  coverage data; a `NotImplementedError` or `LoadError` raised while a file's data is read is a
  defect and propagates instead of being rendered as a decode error.
- Methods defined at the top level are named after their owner — `Object#name` for a plain `def`
  (the name SimpleCov's method coverage reports too) and `main.name` for a singleton definition —
  instead of a bare `#name` / `.name`.
- A method deficit is renamed after the resolver's node only when that node carries the method's
  own name, so two definitions on one line (`def a; 1; end; def b; 2; end`) no longer report `a`
  as `b`.
- An empty snippet (a file that cannot be read) renders as a code span holding one space instead
  of two bare backticks, which CommonMark shows literally.
- `DeficitGroup` no longer relies on `sorbet-runtime` prop defaults, which fail on JRuby.
- JRuby and TruffleRuby test runs: SimpleCov's engine gate (`branch_coverage?` /
  `method_coverage?`) is lifted for the examples, so branch and method rendering is exercised
  with hand-built data there; in-process coverage results go through `SimpleCov::ResultAdapter`;
  the end-to-end spec expects what such an engine produces (an `N/A` branch line, line deficits
  only, no bypass for a branch-scoped directive); and every example resets the formatter's
  process-global configuration, so the suite's own digest always lands at
  `coverage/ai_report.md`.
- Windows test run: fixture sources are written byte for byte (`File.binwrite`), and CRLF
  sources are covered on every platform.
- The gemspec's unsigned-build override uses an absolute path, so loading the gemspec by a
  relative path (`Gem::Specification.load('simplecov-ai.gemspec')`, as `rake build` does) no
  longer leaks a working-directory-relative path into `Gem.default_key_path`.

### Changed

- The `simplecov` runtime dependency is bounded to `>= 0.18, < 2.0`.
- Parsing prefers Prism's `parser`-compatible translation on Ruby >= 3.3 (the exact grammar of
  the running Ruby, roughly twice as fast) when Prism >= 1.2 and `parser` >= 3.3.7.2 are
  installed; otherwise the `parser` gem grammar matching the running Ruby is loaded
  (`parser/current`, muted, as a last resort). Ruby 2.7–3.2 always use the `parser` gem.
- The truncation notice now reads `The report reached the maximum token constraint (N kB) and
  was truncated: X deficit file(s) and Y bypass file(s) omitted or cut short. …` and closes the
  report after the bypass section.
- Bypass entries quote the directive comment verbatim, for example `` Coverage explicitly
  ignored via `# :nocov:`. `` (previously `:nocov:`).
- Bypass auditing skips AST parsing for files SimpleCov skipped nothing in.
- Occurrence disambiguation for repeated snippets is indexed per node (linear) rather than
  re-scanning the node span for every deficit.
- The `parser` runtime dependency is bounded to `>= 3.1.0, < 4`, mirroring the `simplecov < 2.0`
  ceiling: the grammar table and the hand-written RBI overlay only know the 3.x line.
- Gem metadata gains `bug_tracker_uri` and `documentation_uri`.
- The Windows, JRuby and TruffleRuby CI jobs are blocking (30-minute timeout); `rake check:jruby`,
  `rake check:truffleruby` and `rake 'check:ruby[<version>]'` run the suite in the engine's Docker
  image; the suite's own 100% coverage mandate is enforced on MRI only.
- `.ruby-version` pins Ruby 4.0, the Ruby `Gemfile.lock` is resolved on, so a version manager
  and Dependabot's bundler updates resolve with the same Ruby.

### Added

- SimpleCov >= 1.0 method coverage (`enable_coverage :method`): the header gains a
  `**Global Method Coverage:**` line (only when methods were measured), the status and the
  fully-covered check account for it, and every never-invoked method is listed as
  ``**Method Deficit:** [L28-31] `Sample::Calc#never_called` never invoked`` under its node.
- The formatter prints `AI coverage digest written to <path>` on STDOUT after writing the
  report (or the digest itself when `output_to_console` is set).
- Configuration attributes are validated on assignment: a value of the wrong type raises
  `TypeError` at the point of assignment (including `output_to_console=` and
  `include_bypasses=`, which now reject non-booleans), and out-of-range values (non-positive
  sizes, unknown granularity, a blank `report_path` or one containing a NUL byte) raise
  `ArgumentError` immediately rather than failing deep in coverage processing.
- `SimpleCov::Formatter::AIFormatter.reset_configuration!` for test isolation.

### Security

- Every snippet, node name, file path, branch type and bypass reason is rendered as a CommonMark
  code span whose backtick fence is longer than any backtick run in the content, so a backtick in
  source text or in a directive comment (a `# simplecov:disable` comment carrying Markdown,
  for instance) cannot close the span early and inject Markdown structure into the digest.
  Snippets are now quoted verbatim instead of having their backticks replaced.
- Gem signing is opt-in via `SIMPLECOV_AI_SIGN`. When set, the private key must exist and must
  match `certs/simplecov-ai-public_cert.pem` or the build fails loudly; when unset, the gem is
  built unsigned even if a `~/.gem/gem-private_key.pem` belonging to another certificate is
  present. The release workflow sets the variable only when the `GEM_PRIVATE_KEY` secret exists
  and verifies that a requested signature is present in the built gem.
- Development dependencies updated; `json` moves to 2.21.2 (CVE-2026-71847).

### Internal (development)

- Tapioca-generated gem RBIs (`sorbet/rbi/gems/`) replace the hidden-definitions RBI, and
  `srb tc --typed strong` passes on current Sorbet.
- `Gemfile.lock` is committed (resolved on Ruby 4.0) for the single-version gates; the CI test
  matrix resolves dependencies per Ruby. The Sorbet toolchain moved to the `Gemfile` behind an
  MRI/non-Windows guard so the bundle installs on Windows, JRuby and TruffleRuby.
- `bundle exec rake` runs every gate (`spec`, `rubocop`, `typecheck`, `docs`, `audit`, `build`);
  `bin/setup`, `bin/check-ruby` (any Ruby in Docker), `rake quality` (reek, flay, flog,
  debride) and `rake rbi` are added.
- CI adds actionlint, zizmor, markdownlint, typos, bundler-audit, a strict gem build with a
  clean-`GEM_HOME` install smoke test, Semgrep, Gitleaks, CodeQL, the OpenSSF Scorecard, a
  SimpleCov 0.18 / 0.21 / 0.22 / 1.0 / 1.1 compatibility matrix and Windows, JRuby and
  TruffleRuby runs; all actions are SHA-pinned and updated by Dependabot.
- Releases verify that `lib/simplecov-ai/version.rb` matches the tag and refuse to publish
  without a `CHANGELOG.md` heading for it.
- The test suite drives the formatter with real SimpleCov objects, with `sorbet-runtime` signature
  checks enabled, across SimpleCov 0.18–1.1.
- Mutation testing with mutant is a blocking gate (`rake mutant`; 100% of mutations killed). The
  suite additionally runs an end-to-end child-process spec through SimpleCov's real result-merging
  path, a resolver run over the sources of every gem in the bundle, seeded property and fuzz
  specs, treats Ruby warnings emitted from `lib/` as failures (`RUBYOPT=-w`), and enforces 100%
  method coverage on SimpleCov >= 1.0.

## [0.10.6] - 2026-05-21

### Fixed

- The global branch coverage percentage reports `100%` instead of `0%` when SimpleCov records
  zero (or no) branches, so a project without conditionals is no longer reported as failing
  branch coverage.

### Changed

- The gem's own test suite now enforces 100% line and branch coverage.

## [0.10.5] - 2026-05-20

### Added

- Branch deficits are enriched with SimpleCov's column offsets, so a missed branch quotes the
  exact inline expression (for example only the `else` arm) instead of the whole line, and each
  branch deficit is labelled with its line range and branch type
  (`[L12] Missing coverage for else branch: ...`).
- Fixture suites covering exhaustive branching shapes and metaprogramming constructs
  (`Struct.new`, `Class.new`, `Data.define`, `class << self`).

### Changed

- A file only counts as fully covered when both its line and its branch coverage are 100%, so
  files with missed branches are no longer omitted from the digest.
- Configuration defaults are exposed as `Configuration::DEFAULT_*` constants; the truncation
  notice and other shared strings moved to named constants.
- The gem's own quality bar now includes the RuboCop Sorbet/RSpec/Performance/ThreadSafety
  rule sets.

## [0.10.4] - 2026-04-25

### Fixed

- `:nocov:` bypasses are attributed to the innermost enclosing semantic node only, instead of to
  every enclosing module, class and method.
- Deficits are grouped by the innermost enclosing node (the most specific method rather than the
  outer class) and listed in source order.
- The minimum Ruby version is declared correctly as `>= 2.7.0`.

### Changed

- `Gemfile.lock` is no longer committed; each Ruby in the CI matrix resolves its own dependency
  set.
- The root-cause analyses behind the fixes in this release are recorded in the commit history
  (formerly `BUGS.md`).

## [0.10.3] - 2026-04-24

### Added

- README documentation covering installation, configuration and example output.

### Fixed

- `granularity = :coarse` now emits a single summary line per semantic node instead of the
  per-line detail, as documented.
- Identical snippets within one semantic node are disambiguated with an
  `(Occurrence N of M)` marker.
- Removed the accidental self-dependency from the gemspec and the `parallel` version pin that
  had been added for Ruby 3.2 CI compatibility.

### Changed

- The Markdown builder was split into dedicated deficit, bypass, grouping and snippet
  components, and the code base moved to `srb tc --typed strong` with tapioca-managed RBIs.

## [0.10.2] - 2026-04-22

### Fixed

- Re-release of 0.10.1 with the packaging metadata corrected.

## [0.10.1] - 2026-04-22

### Fixed

- The `## Coverage Deficits` section is omitted entirely when every file is fully covered,
  instead of rendering an empty heading.
- Sorbet `typed: strong` compliance fixes in the Markdown builder.

## [0.10.0] - 2026-04-22

### Added

- Initial public release: a `SimpleCov::Formatter` that writes a token-efficient Markdown
  digest mapping missed lines and branches to their enclosing modules, classes and methods via
  the `parser` AST, with configurable `report_path`, `max_file_size_kb`, `max_snippet_lines`,
  `output_to_console`, `granularity` and `include_bypasses`, a truncation notice for oversized
  reports and an audit section listing `:nocov:` bypasses.
- Signed gem releases (public certificate in `certs/`).

[Unreleased]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.11.0...HEAD
[0.11.0]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.6...v0.11.0
[0.10.6]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.5...v0.10.6
[0.10.5]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.4...v0.10.5
[0.10.4]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.3...v0.10.4
[0.10.3]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.2...v0.10.3
[0.10.2]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.1...v0.10.2
[0.10.1]: https://github.com/VitaliiLazebnyi/simplecov-ai/compare/v0.10.0...v0.10.1
[0.10.0]: https://github.com/VitaliiLazebnyi/simplecov-ai/releases/tag/v0.10.0
