---
name: command-test-conventions
description: "Conventions for writing and reviewing unit and integration tests for Git::Commands::* classes. Use when scaffolding new command tests or auditing existing ones."
---

# Command Test Conventions

Conventions for writing and reviewing unit and integration tests for
`Git::Commands::*` classes.

## Contents

- [Contents](#contents)
- [How to use this skill](#how-to-use-this-skill)
- [Related skills](#related-skills)
- [Input](#input)
  - [Version-aware test scope](#version-aware-test-scope)
- [Reference](#reference)
  - [Unit tests](#unit-tests)
    - [Cover these cases](#cover-these-cases)
    - [Expectations for command invocation](#expectations-for-command-invocation)
    - [`#initialize` — omit from command specs](#initialize--omit-from-command-specs)
    - [Unit test grouping](#unit-test-grouping)
  - [Integration tests](#integration-tests)
    - [Integration test grouping](#integration-test-grouping)
    - [Guard tests for options introduced after the minimum supported Git version](#guard-tests-for-options-introduced-after-the-minimum-supported-git-version)
    - [Additional integration conventions](#additional-integration-conventions)
  - [Shared conventions](#shared-conventions)
- [Workflow](#workflow)
- [Output](#output)

## How to use this skill

Attach this file to your Copilot Chat context, then invoke with the spec file(s)
to write or review. Include the corresponding command class for context. Examples:

```text
Using the Command Test Conventions skill, scaffold tests for Git::Commands::Branch::Create.
```

```text
Command Test Conventions review: spec/unit/git/commands/branch/create_spec.rb.
```

## Related skills

- [RSpec Unit Testing Standards](../rspec-unit-testing-standards/SKILL.md),
  [RSpec Integration Testing Standards](../rspec-integration-testing-standards/SKILL.md),
  and [RSpec Base Standards](../rspec-base-standards/SKILL.md) — baseline RSpec rules
  for unit and integration specs; this skill adds command-specific conventions on top
- [Review Arguments DSL](../review-arguments-dsl/SKILL.md) — verifying DSL entries
  match git CLI
- [Command Implementation](../command-implementation/SKILL.md) — class
  structure, phased rollout gates, and internal compatibility contracts
- [Command YARD Documentation](../command-yard-documentation/SKILL.md)
  — documentation completeness for command classes

## Input

The invocation needs the unit and/or integration spec file(s) to review. Including
the corresponding command source file provides useful context for verifying argument
coverage.

**Prerequisite:** Apply the [RSpec Unit Testing
Standards](../rspec-unit-testing-standards/SKILL.md) skill in full before beginning
on a unit spec, and the [RSpec Integration Testing
Standards](../rspec-integration-testing-standards/SKILL.md) skill on an integration
spec. Each loads the [RSpec base standards](../rspec-base-standards/SKILL.md) first.
Together they define the baseline rules this skill extends. Without them, MUST-level
structural, naming, stubbing, and coverage checks will not be applied.

### Version-aware test scope

Before deciding that test coverage is missing for an option, alias, or flag
form, determine the repository's minimum supported Git version from project
metadata. In this repository, `git.gemspec` declares `git 2.43.0 or greater`.

Coverage expectations for CLI forms must be based on the minimum supported Git
version, not only on the locally installed Git. Use version-matched upstream
documentation first, version-matched upstream source when needed, and local
`git <command> -h` output only as a supplemental check.

Do not require tests for newer-version-only forms that are not supported by the
minimum supported Git version. Symmetrically, if the local Git omits or
abbreviates a form that is supported in the minimum version, tests should still
cover the minimum-version behavior.

## Reference

### Unit tests

Unit tests verify CLI argument building and command-layer behavior for each command.

#### Cover these cases

- Base invocation (no options): verify literals and return pass-through. Store the
  `.and_return` value in an `expected_result` variable and assert `expect(result).to
  eq(expected_result)` to verify that `#call` passes through what
  `execution_context.command_capturing` returns. This assertion belongs only in the
  base invocation test — do not repeat it in every test.
- Each positional operand variation (e.g., single value, multiple values)
- Each flag option, including aliases (e.g., `:force` and `:f`)
- `max_times:` flag options: test with `true` (emits once) and the maximum integer
  (emits N times), plus each alias with `true`
- Flag options combined with operands where meaningful (e.g., an option that modifies
  how operands are interpreted)
- Value options with each accepted form (e.g., boolean `true` vs a string value like
  `'lines,cumulative'`)
- Pathspecs or other repeatable/`end_of_options`-based operands, both alone and
  combined with preceding operands
- Execution options forwarding where applicable (e.g., `timeout:`)
- Exit-status behavior for commands using `allow_exit_status` with a non-default
  range: test that exit codes within the declared range return a result without
  raising, and that exit codes outside the range raise `FailedError`. For example, if
  the command declares `allow_exit_status 0..1`, test that exit codes 0 and 1
  succeed, and that exit codes 2 and 128 raise `FailedError`. Commands that only
  succeed at exit code 0 (the default) do not need a unit-level exit code test — the
  integration error-handling test covers that path.
- Input validation (`ArgumentError`) for per-argument validation failures: unknown
  options, `required:` violations, `type:` mismatches, etc. Command classes generally
  do **not** declare cross-argument constraint methods (`conflicts`, `requires`,
  `requires_one_of`, `requires_exactly_one_of`, `forbid_values`, `allowed_values`,
  etc.) — git validates its own option semantics. Every constraint a command *does*
  declare gets an `ArgumentError` test. What makes a constraint permitted is defined in
  [Project Context — Validation Boundaries](../project-context/SKILL.md#validation-boundaries).

#### Expectations for command invocation

Use the `expect_command_capturing` helper from `spec_helper.rb` (or
`expect_command_streaming` for streaming commands) which automatically includes
`raise_on_failure: false`:

```ruby
expect_command_capturing('clone', '--', url, dir).and_return(command_result)
```

When testing execution options, include forwarded keywords:

```ruby
expect_command_capturing('clone', '--', url, dir, timeout: 30).and_return(command_result)
```

These helpers expand to `expect(execution_context).to receive(:command_capturing)...`
— `expect` rather than `allow` because the call itself (the correct arguments
reaching git) is the behavior under test. See the rule on `allow` and `expect` in the
[RSpec base standards](../rspec-base-standards/SKILL.md).

##### Expectations for stdin-feeding commands

Commands that use `Base#with_stdin` pass an `IO` pipe read end as `in:` to
`execution_context.command_capturing`. Unit tests must capture that IO object and
assert its content. Use a block form on the `expect` to intercept keyword arguments:

```ruby
# Helper defined in the spec file. The mode flag is an ordinary option on the class,
# so it is passed in by the caller rather than baked into the helper:
def expect_batch_command(*expected_cli_args, stdin_content: nil, **extra_opts)
  expect(execution_context).to receive(:command_capturing) do |*args, **kwargs|
    expect(args).to eq(['cat-file', *expected_cli_args])
    expect(kwargs).to include(raise_on_failure: false, **extra_opts)
    expect(kwargs[:in].read).to eq(stdin_content) if stdin_content
    command_result
  end
end

# Usage:
it 'passes the object via stdin and runs --batch-check' do
  expect_batch_command('--batch-check', stdin_content: "HEAD\n")
  command.call('HEAD', batch_check: true)
end

it 'writes each object on its own line to stdin' do
  expect_batch_command('--batch-check', stdin_content: "HEAD\nv1.0\nabc123\n")
  command.call('HEAD', 'v1.0', 'abc123', batch_check: true)
end

it 'includes --batch-all-objects and writes nothing to stdin' do
  expect_batch_command('--batch-check', '--batch-all-objects', stdin_content: '')
  command.call(batch_all_objects: true, batch_check: true)
end

# argv-invisible argument exception: :object is skip_cli: true, so it reaches git
# over stdin and never in argv. Git has no token to detect these incompatibilities
# with, so Ruby must enforce them.
# conflicts: can't pass objects AND bypass stdin; requires_one_of: must choose one.
it 'raises when mutually exclusive DSL inputs are combined' do
  expect { command.call('HEAD', batch_all_objects: true, batch_check: true) }
    .to raise_error(ArgumentError, /cannot specify :object and :batch_all_objects/)
end
```

`kwargs[:in].read` works because `Base#with_stdin` writes to stdin on a background
thread and yields the read end immediately; the `read` call blocks until the writer
thread closes the pipe and EOF is reached, so the full content is returned. Test
`stdin_content: ''` explicitly for the no-input case (e.g. `--batch-all-objects`) to
confirm nothing is written.

##### What not to test

Unit tests should exercise each **code path** through the command, not each possible
**input value**. Avoid these patterns:

- **`option: false` for any `flag_option`.** Passing `false` to a `flag_option`
  (negatable or non-negatable) produces no output — identical to the base invocation
  with no options. The "no arguments" test already covers this path. To exercise the
  negative form of a negatable flag, use the `no_` companion key: e.g.:
  `no_single_branch: true` emits `--no-single-branch`, which is a distinct code path
  worth testing.
- **Repeating the return value assertion.** The base invocation test asserts
  `expect(result).to eq(expected_result)` once as a contract check. Do not repeat
  this assertion in other tests — one check per file is sufficient.
- **Intermediate integers for `max_times:` flags.** When a flag declares
  `max_times: N`, test only `true` and the max integer N. Do not test intermediate
  values (e.g. `force: 1` when `max_times: 2`) — the DSL handles all valid integers
  uniformly and intermediate values exercise the same code path.
- **String-variant pass-through tests.** Do not write multiple tests that pass
  different string values through the same positional argument or value option. Tests
  like "handles paths with spaces" and "handles paths with unicode" exercise the same
  code path — the command passes strings unchanged. One test per operand/option is
  sufficient.
- **Multiple format variants for the same operand.** For example, a stash command
  that accepts a stash reference does not need separate tests for `stash@{0}`,
  `stash@{2}`, and `1` — they all flow through the same positional argument.
- **Varying mocked stdout for the same invocation.** If the command has no output
  parsing, testing the same `#call` with different mocked stdout values exercises
  identical code. One test is sufficient unless the command parses or branches on the
  output.

The `Arguments` DSL has its own comprehensive spec (`arguments_spec.rb`) that tests
flag handling, value options, positionals, `end_of_options`, edge cases, and error
conditions. Command specs should test that the command **uses** the DSL correctly
(i.e., the right arguments reach `execution_context.command_capturing`), not re-test
the DSL's own behavior.

Two specific DSL re-test patterns that commonly appear but should be avoided:

- **`end_of_options` protection tests (dash-prefixed operands).** When a command
  declares `end_of_options`, the existing operand tests already verify that `'--'`
  appears before operands in the expected argv sequence. Do **not** add a separate
  test that passes a dash-prefixed operand (e.g. `'-feature'`) to prove the
  separator prevents misinterpretation: a dash-prefixed string exercises the
  identical code path as any other string, and the DSL spec (`arguments_spec.rb`)
  already covers `end_of_options` protection. The command spec only needs to show
  `'--'` at the right position; the DSL spec demonstrates why that matters.
- **`required:` operand rejection tests.** When a command declares
  `operand :name, required: true`, do not test that calling with no arguments
  raises `ArgumentError` — the DSL spec covers required-operand validation. The
  command spec should test what happens when the operand IS provided, not that
  the DSL reports missing-argument errors correctly.

**Policy vs. interface testing:** Command classes are neutral, faithful
representations of the git CLI. Their unit tests verify CLI argument building (the
neutral interface), not policy enforcement. Tests should **not** hardcode policy
assumptions — for example, a command spec should not always pass `no_edit: true` or
expect `--no-edit` unless the test is specifically exercising that option.

> **Anti-pattern:** every `it` block in a command spec passes `no_edit: true`,
> `no_progress: true`, or `no_color: true` — this tests the facade's policy, not
> the command's interface.
>
> **Correct pattern:** test each option independently (`it 'passes --no-edit
> when no_edit is true'`); test the default (no option passed) separately. Policy
> enforcement (which options the facade passes and why) is tested at the facade
> layer (for example, `spec/unit/git/repository/remote_operations_spec.rb`).

**Where to test policy enforcement:** Policy tests belong in the facade layer,
not in command specs. When a `Git::Repository::*` facade method sets policy defaults like
`no_edit: true` or `no_progress: true`, the corresponding facade unit spec
(e.g. `spec/unit/git/repository/remote_operations_spec.rb`) should verify those defaults reach the command:

```ruby
# spec/unit/git/repository/remote_operations_spec.rb — facade policy-default test
describe '#pull' do
  let(:pull_command) { instance_double(Git::Commands::Pull) }
  let(:pull_result) { command_result('') }

  it 'adds no_edit: true and no_progress: true for non-interactive execution' do
    expect(Git::Commands::Pull).to receive(:new).with(execution_context).and_return(pull_command)
    expect(pull_command)
      .to receive(:call).with('origin', 'main', no_edit: true, no_progress: true).and_return(pull_result)
    described_instance.pull('origin', 'main')
  end
end
```

This separation ensures:
- Command specs verify the **neutral interface** (every option works correctly)
- Facade specs verify the **policy** (the right options are passed and why)
- An AI sees exactly where each concern is tested and does not conflate them

See "Command-layer neutrality" in CONTRIBUTING.md.

#### `#initialize` — omit from command specs

**Do not write a `describe '#initialize'` block in command specs.** This follows from
the unit standards' rule on the examples a constructor earns, which gives a
constructor a group only when a public reader can see what it stored.
`Base#initialize` stores `@execution_context` with no `attr_reader`, so there is
nothing to pass to `have_attributes`, and the fallback, `not_to raise_error`, fails
the base standards' rule on asserting observable behavior. What a group would give
is covered anyway:

- *Documentation:* the `let(:command) { described_class.new(execution_context) }`
  declaration at the top of every spec documents the constructor signature as
  clearly as a dedicated block would.
- *Accidental-override guard:* `let(:command)` is evaluated before every example. If
  a subclass accidentally introduced a `def initialize` with a different signature,
  every test in the file would immediately raise `ArgumentError`.
- `Base#initialize` itself is covered by `base_spec.rb`.

**Required fix if found:** Remove any `describe '#initialize'` block that contains
only `expect { described_class.new(execution_context) }.not_to raise_error` — it
fails the rule on asserting observable behavior and provides no coverage value.

#### Unit test grouping

Unit tests are organized under `describe '#call'` with three sections:

1. **Argument building** (the bulk) — flat `context` blocks, one per option/operand
   variation. These are always present and come first.
2. **`context 'exit code handling'`** — only for commands with `allow_exit_status`
   ranges beyond `0..0`. Uses mocked exit codes via `command_result` helper to test
   that exit codes within the allowed range return a result and exit codes outside
   the range raise `FailedError`.
3. **`context 'input validation'`** — only for commands with validation rules. Covers
   unsupported options and required arguments that raise `ArgumentError`.
   Cross-argument constraints are usually absent, so there is usually nothing to
   test here. Test whatever constraints a command *does* declare (e.g.
   `conflicts :object, :batch_all_objects` and `requires_one_of :object,
   :batch_all_objects` in `cat-file --batch`, or `conflicts :output, :out` in
   `archive`) — what makes a constraint permitted is defined in
   [Project Context — Validation Boundaries](../project-context/SKILL.md#validation-boundaries).

The exit code and input validation blocks are optional — include them only when the
command has those behaviors. They always appear at the end of `#call`, in that order.

**Required fix if found:** The section names `'exit code handling'` and `'input
validation'` are exact string literals — do not paraphrase. A context named
`'with an unsupported option'` or `'when the option is invalid'` instead of
`'input validation'` MUST be renamed. These names are load-bearing identifiers: they
signal to reviewers at a glance which structural section they are looking at and what
it may or may not contain.

Unit test descriptions should be concise and action-oriented. Use descriptions like
"includes the --cached flag", "passes both commits as operands", "combines commit
with pathspecs".

**Always use the emitted long-flag form in descriptions, never a short alias.** The
DSL canonicalises aliases to the long form (e.g. `:q` → `--quiet`, `:f` → `--force`).
Writing `'adds -q flag'` in an `it` description is misleading because the actual token
asserted in the expectation is `'--quiet'`. Use `'adds --quiet flag'` instead.

> **Exception to the RSpec base standards' rules on `subject`, `let` ordering, and
> `described_instance`:** Command unit tests intentionally omit `subject` within
> `describe '#call'`. Because each test exercises a different argument combination,
> there is no single fixed call expressible as a shared `subject`. Use `let(:command)`
> at the `RSpec.describe` level and call `command.call(...)` directly inside each `it`
> block, overriding `let` inputs per `context` block as needed.

**Example with all three sections:**

```ruby
RSpec.describe Git::Commands::Branch::Delete do
  # Duck-type collaborator: command specs depend on the #command_capturing interface,
  # not a single concrete ExecutionContext class.
  let(:execution_context) { double('ExecutionContext') }
  let(:command) { described_class.new(execution_context) }

  describe '#call' do
    # Argument building — flat contexts
    context 'with single branch name' do
      it 'passes the branch name' do
        expected_result = command_result('Deleted branch feature.')
        expect_command_capturing('branch', '-d', 'feature').and_return(expected_result)
        result = command.call('feature')
        expect(result).to eq(expected_result)
      end
    end

    context 'with :force option' do
      # ...
    end

    # Exit code handling — only when command declares allow_exit_status
    context 'exit code handling' do
      it 'returns result for exit code 0' do
        # ... mock exit code 0, assert result returned ...
      end

      it 'returns result for exit code 1 (partial failure)' do
        # ... mock exit code 1, assert result returned ...
      end

      it 'raises FailedError for exit code > 1' do
        # ... mock exit code 128, assert FailedError raised ...
      end
    end

    # Input validation — only when command validates input
    context 'input validation' do
      it 'raises ArgumentError for unsupported options' do
        expect { command.call('branch', invalid: true) }
          .to raise_error(ArgumentError, /Unsupported options/)
      end
    end
  end
end
```

**Example with argument building only** (no custom exit codes, no validation):

```ruby
RSpec.describe Git::Commands::Stash::Pop do
  # Duck-type collaborator: command specs depend on the #command_capturing interface,
  # not a single concrete ExecutionContext class.
  let(:execution_context) { double('ExecutionContext') }
  let(:command) { described_class.new(execution_context) }

  describe '#call' do
    context 'with no arguments' do
      # ...
    end

    context 'with stash reference' do
      # ...
    end

    context 'with :index option' do
      # ...
    end
  end
end
```

### Integration tests

Integration tests are minimal. They confirm that the command executes successfully
against a real git repository and, in the cases listed below, that git reads the
command's arguments as the command intends. They should NOT test git's output format
or parsing behavior, which belong in parser specs and facade/end-to-end specs. Where an
example checks output, the example looks for a value the test controls, such as the
name of a file the test wrote.

Each integration spec file tests exactly **one command class**. Do not create
multi-command workflow specs that chain commands together — that is the concern of
facade or end-to-end tests.

Integration tests should only cover:

- A smoke test: calling with valid arguments returns a `Git::CommandLine::Result` with
  expected output (e.g., non-empty for commands that produce output)
- Exit codes from real git: one test per success exit code, exercised through real git
  invocations that naturally produce each code. For example, for `git diff`: identical
  refs produce exit code 0 with empty output; with `--exit-code`, differing refs produce
  exit code 1 with output that names the changed file. This confirms that real git
  returns the exit codes the command's `allow_exit_status` range expects.
- Error handling: invalid input (e.g., a nonexistent ref) raises `FailedError`.
  **Every command must have at least one error handling test.** Even commands with
  non-default `allow_exit_status` ranges can be forced to fail (e.g., by removing
  `.git` to trigger exit code 128).
- How git reads the arguments: one example for a belief about what git takes the
  command's arguments to mean. A unit spec asserts the arguments the command passes, and
  cannot show how git reads them. A fix for a bug that came from a wrong belief must add
  the example, and the example fails without the fix. Without a bug, the example is
  allowed only when the command's `arguments` block uses one of these forms:
  - An option with an optional value that is passed as a separate argument: a
    `flag_or_value_option` without `inline: true`. The example shows which argument git
    reads as the option's value. `--contains` is one case. Git reads the argument after
    a bare `--contains` as the commit for `--contains`, so
    `git branch --list --contains -- <pattern>` fails although a unit spec for those
    arguments passes.
  - An operand that git passes to another git command, or parses a second time, and
    that does not declare `reject_option_like: true`. The `--` the command emits does
    not reach the second parse, so the example shows that git reads a value that starts
    with `-` as an operand. The "Option-like Operand Rejection" section of the class
    documentation in
    [lib/git/commands/arguments.rb](../../../lib/git/commands/arguments.rb) describes
    these operands.
  - Arguments whose meaning depends on their position: operands on both sides of `--`,
    or an `end_of_options` with a terminator other than `--`. The example shows that git
    reads each operand in the role the command gives the operand, such as a revision
    before `--` and a path after `--`. For a terminator other than `--`, the example
    shows that git reads no argument after the terminator as an option.

  The example asserts a value the test controls and names the belief in its
  description. Write one example per belief, not one per option or input that depends on
  the belief.

**Do not** write integration tests that assert on git's output format (e.g., matching
specific line patterns, status letters, or header syntax). The command's job is to
pass the correct arguments to git and return the result — verifying git's formatting
behavior is testing git, not the command. If a particular flag needs to be tested
(e.g., `-M` for rename detection), verify the flag appears in the arguments via a
unit test.

> **Branch workflow:** Implement any new or updated tests on a feature branch. Never
> commit or push directly to `main` — open a pull request when changes are ready to
> merge.

#### Integration test grouping

Integration tests must be organized into two `context` blocks under `#call`:

- `context 'when the command succeeds'` holds the smoke test, one example per success
  exit code, and any example for how git reads the arguments. Option-by-option cases
  belong in the unit spec.
- `context 'when the command fails'` holds the error handling tests (`FailedError`).

This grouping provides a consistent structure across all command specs and makes it
immediately clear which tests cover the happy path vs. error conditions.

**Simple command example** (default exit code handling):

```ruby
RSpec.describe Git::Commands::Add, :integration do
  include_context 'in an empty repository'

  subject(:command) { described_class.new(execution_context) }

  describe '#call' do
    context 'when the command succeeds' do
      it 'returns a Git::CommandLine::Result' do
        # ... valid invocation ...
      end
    end

    context 'when the command fails' do
      it 'raises FailedError with a nonexistent path' do
        # The message starts with the command line, which always contains the input;
        # check the input against what git wrote
        expect { command.call('nonexistent.txt') }
          .to raise_error(Git::FailedError) { |error| expect(error.result.stderr).to include('nonexistent.txt') }
      end
    end
  end
end
```

**Custom exit code example** (command declares `allow_exit_status`):

```ruby
RSpec.describe Git::Commands::Diff, :integration do
  include_context 'in an empty repository'

  subject(:command) { described_class.new(execution_context) }

  before do
    write_file('README.md', "first\n")
    repo.add('README.md')
    repo.commit('Initial commit')
    repo.tag_create('initial')
    write_file('README.md', "second\n")
    repo.add('README.md')
    repo.commit('Change README')
    repo.tag_create('changed')
  end

  describe '#call' do
    context 'when the command succeeds' do
      it 'returns exit code 0 with no output when the refs match' do
        result = command.call('initial', 'initial', exit_code: true)
        expect(result.status.exitstatus).to eq(0)
        expect(result.stdout).to eq('')
      end

      it 'returns exit code 1 naming the changed file when the refs differ' do
        result = command.call('initial', 'changed', exit_code: true)
        expect(result.status.exitstatus).to eq(1)
        expect(result.stdout).to include('README.md')
      end
    end

    context 'when the command fails' do
      it 'raises FailedError for invalid revision' do
        expect { command.call('nonexistent-ref') }
          .to raise_error(Git::FailedError) { |error| expect(error.result.stderr).to include('nonexistent-ref') }
      end
    end
  end
end
```

Both success examples pass `exit_code: true`. Without `--exit-code`, `git diff` exits 0
whether or not the refs differ, and the examples would not confirm the exit code. A
command whose `allow_exit_status` admits another success code gets an example for that
code too, as `diff_spec.rb` does for the exit code 2 that `--check` returns.

#### Guard tests for options introduced after the minimum supported Git version

When an integration test exercises an option that was introduced after the minimum
supported Git version (2.43.0), guard the example with
`skip: unless_git(minimum_version, feature_description)` to prevent failures on
installations that do not yet have the required Git version. The `unless_git` helper
is defined in `spec/spec_helper.rb`:

- Returns `false` when the installed Git meets the minimum version (tests run normally).
- Returns a human-readable skip reason string when the installed Git is too old
  (RSpec skips the example).

Apply the guard to individual `it` blocks when only some tests in a context require a
newer version. Apply it to a `context` or `describe` block when **all** tests in that
group require the same minimum version.

```ruby
# ✅ Only some examples need a newer git — guard each such `it`
it 'moves every ref in the batch when called with :batch_updates',
   skip: unless_git('2.47.0', 'git update-ref --batch-updates') do
  # ... assert each ref the example created now points at the commit it named
end

# ✅ Every example needs the same version — guard the describe block
RSpec.describe Git::Commands::Am::Retry, :integration,
               skip: unless_git('2.46.0', 'git am --retry') do
  # ...
end
```

Determine the correct minimum version by checking version-matched upstream git
documentation (e.g., `https://git-scm.com/docs/git-worktree/2.33.0`) rather than
relying only on the locally installed git binary.

#### Additional integration conventions

**Always specify `initial_branch: 'main'` when calling `Git.init` in test setup.**
The `in an empty repository` shared context already does this for the primary repo,
but tests that create *additional* repositories in a `before` block (e.g., a bare
remote, a second clone target) must pass `initial_branch: 'main'` explicitly to
`Git.init`. Without it, the repo's `HEAD` points to whatever `init.defaultBranch`
is set to on the CI runner or developer's machine, making the test non-deterministic:

```ruby
# ❌ Fragile — HEAD points to the system default branch name
Git.init(bare_dir, bare: true)

# ✅ Correct — HEAD always points to 'main'
Git.init(bare_dir, bare: true, initial_branch: 'main')
```

**Starting git in setup.** Follow the rule on starting git in the [RSpec Integration
Testing Standards](../rspec-integration-testing-standards/SKILL.md): use the facade on
`repo` when it has a method for the setup, and
`execution_context.command_capturing` otherwise, never another command class. Start
no other process except under the exceptions that rule lists. For non-git operations
(file creation, directory manipulation, etc.), use Ruby's standard library
(`FileUtils`, `File`, `Dir`) instead of shelling out.

**Write cross-platform tests.** Avoid Unix-specific paths like `/dev/null`,
`/dev/zero`, or hardcoded `/tmp`. Use Ruby's standard library for temporary files and
directories (`Dir.mktmpdir`, `Tempfile`), and use `File.join` for path construction.
When creating failure scenarios, use portable approaches (e.g., create a regular file
and try to use it where a directory is expected) rather than platform-specific
tricks.

### Shared conventions

**Do not use other Commands classes in tests.** Each spec tests exactly one command
class. Use `execution_context.command_capturing`, `repo`, or standard library methods
for setup instead of instantiating other Commands classes. This maintains test
isolation and prevents bugs in one command from breaking another command's tests.

**Require only the command under test.** A unit spec follows the rule on requiring the
spec helper and the file under test in the [RSpec Unit Testing
Standards](../rspec-unit-testing-standards/SKILL.md) (MUST). An integration spec
follows the "Requires and metadata" change in the [RSpec Integration Testing
Standards](../rspec-integration-testing-standards/SKILL.md), which also allows the
standard library its body uses. In both, do not require other command classes even if
they are not instantiated — unused requires create false coupling between specs.

**Version-dependent tests.** Guard an example that needs a newer git with
`skip: unless_git(...)` metadata, as in
[Guard tests for options introduced after the minimum supported Git
version](#guard-tests-for-options-introduced-after-the-minimum-supported-git-version).
A guard that reads a `let`, such as `repo`, cannot be metadata, because metadata is
evaluated in the group body, where no `let` exists yet; call `skip` inside the `it`
instead.

**Test descriptions must match assertions.** See the rule that each `it` asserts one
concept and its description matches the assertion, in the [RSpec base
standards](../rspec-base-standards/SKILL.md) (MUST). This applies equally to command
specs: a test described as "includes the --force flag" must assert that the flag
appears in the arguments, not merely that `#call` returns a result.

**Regex patterns** in test assertions should not use Ruby's `/m` modifier unless
intentionally matching across newlines. Git output is line-based, so patterns should
match within single lines.

## Workflow

1. Load the [RSpec Unit Testing Standards](../rspec-unit-testing-standards/SKILL.md)
   skill for unit specs and the [RSpec Integration Testing
   Standards](../rspec-integration-testing-standards/SKILL.md) skill for integration
   specs; each loads the [RSpec base standards](../rspec-base-standards/SKILL.md)
2. Read the spec file(s) under review and the corresponding command source file
3. Determine the minimum supported Git version
   (see [Version-aware test scope](#version-aware-test-scope))
4. Audit each spec against the rules in [Reference](#reference), checking unit and
   integration tests separately
5. Produce the [Output](#output)

## Output

Report only anomalies — skip items that comply. For each issue found, provide:

- **Rule or guideline violated** — cite by name and source skill (e.g., "Edge cases
  sit beside the normal case for their condition, RSpec base standards" or "What not
  to test, Command Test Conventions")
- **Location** — spec file and block path (e.g., `describe '#call' > context 'with
  :force option' > it '...'`)
- **Issue** — one sentence describing what is wrong
- **Fix** — the minimal change needed

Group findings under two headings:

**Required fixes** — MUST-level violations from either skill

**Suggested improvements** — SHOULD-level deviations, ordered by impact

If no issues are found, say so in one sentence and stop.
