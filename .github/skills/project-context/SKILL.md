---
name: project-context
description: 'Reference guide for ruby-git architecture, coding standards, design philosophy, key technical details, and compatibility requirements. Use when answering architecture questions, deciding where new code belongs, reviewing coding standards, or understanding the layered command/parser/facade design.'
---

# Project Context

Reference for ruby-git's architecture, coding standards, design philosophy, and
technical constraints. Load this skill when answering questions about code structure,
where logic belongs, or how the layers interact.

## Contents

- [How to use this skill](#how-to-use-this-skill)
- [Related skills](#related-skills)
- [Architecture & Module Organization](#architecture--module-organization)
- [Layer Responsibilities](#layer-responsibilities)
- [Coding Standards](#coding-standards)
- [Design Philosophy](#design-philosophy)
- [Key Technical Details](#key-technical-details)
- [Compatibility](#compatibility)
- [Performance](#performance)
- [Implementation Notes](#implementation-notes)

## How to use this skill

Attach this file to your Copilot Chat context when you need architecture guidance,
coding standard details, or implementation constraints.

## Related skills

- [Development Workflow](../development-workflow/SKILL.md) — TDD cycle and commit
  conventions for day-to-day work
- [Command Implementation](../command-implementation/SKILL.md) — generating and
  reviewing command classes in the layered architecture
- [Facade Implementation](../facade-implementation/SKILL.md) — generating and
  reviewing `Git::Repository::*` facade methods, the gem's public API layer
- [YARD Documentation](../yard-documentation/SKILL.md) — documentation
  standards

## Architecture & Module Organization

**Key modules and their roles:**

| Class | Role |
| --- | --- |
| `Git::Repository` | Main facade — entry point for all user-facing operations; methods live in `Git::Repository::*` topic modules under `lib/git/repository/`, included into the class |
| `Git::ExecutionContext::*` | Configured subprocess runner; holds binary path, env vars, and global opts; provides `#command_capturing`/`#command_streaming` to command classes |
| `Git::Commands::*` | Command classes: define CLI API, bind args, execute → return `Git::CommandLine::Result` |
| `Git::CommandLine` | Subprocess execution: escaping, timeout, stdout/stderr capture |
| `Git::Parsers::*` | Transform raw stdout into structured data |
| `Git::Object::*` | Immutable Git objects (Commit, Tree, Blob) |
| `Git::StatusInfo` | Immutable working-directory status returned by `Git::Repository#status_info`; holds one `Git::StatusFileInfo` per reported path |
| `Git::Diff` | Diff operations (enumerable `DiffFile` collection) |
| `Git::Log` | Chainable commit-history query builder |
| `Git::BranchInfo` | Immutable branch entry returned by `Git::Repository#branch_list`; branch operations are name-based facade methods |
| `Git::RemoteInfo` | Immutable remote entry returned by `Git::Repository#remote_list`; remote operations are name-based facade methods |
| `Git::WorktreeInfo` | Immutable worktree entry returned by `Git::Repository#worktree_list` and `#worktree_add`; worktree operations are path-based facade methods |
| `Git::StashInfo` | Immutable stash entry returned by `Git::Repository#stash_list` and `#stash_push`; stash operations are name-based facade methods |

**Key directories:**

- `lib/git/` — Core library code
- `lib/git/commands/` — Command classes (new architecture)
- `lib/git/repository/` — Facade topic modules (`Git::Repository::*`)
- `spec/unit/` — RSpec unit tests (mocked execution context)
- `spec/integration/` — RSpec integration tests (real git repositories)
- `spec/support/` — Shared test contexts and helpers
- `archive/` — Frozen records of completed projects, such as
  `archive/v5-redesign/`. History, not current policy; current standards live in
  `.github/skills/`
- `docs/adr/` — decision records (ADRs): why something was decided

## Layer Responsibilities

The three-layer architecture separates concerns cleanly:

```
Git::Repository (facade — topic modules under lib/git/repository/)
  └── Git::Commands::* (defines CLI API, binds args, executes via execution_context)
        └── Git::ExecutionContext::* (configured subprocess runner: env, binary, global opts)
              └── Git::CommandLine (subprocess execution)
```

- **Commands layer** (`Git::Commands::*`): Owns the git CLI contract. Declares
  arguments via DSL, executes command, returns `Git::CommandLine::Result`. No parsing.
  - `literal` entries are **only** for operation selectors (subcommand names,
    mode flags like `--delete` that define what the class does). Output-format
    flags, parser-contract options, and other caller-controlled options belong as
    `flag_option` / `value_option` — not as `literal` entries.
  - Each command class represents **one operation**, not one output format.
    Output-mode flags (`--patch`, `--numstat`, `--raw`, `--format=…`) are options
    declared in the DSL; the facade chooses which to pass. Separate subclasses
    for the same operation with different output modes are an anti-pattern.
- **Parser layer** (`Git::Parsers::*`): Transforms raw stdout/stderr into structured
  Ruby data. No execution.
- **Facade layer** (`Git::Repository::*`): Pre-processes caller arguments, invokes
  the right command class, calls parsers, constructs rich response objects.
  **Parser-contract options** (e.g. `no_color: true`, `pretty: 'raw'`,
  `format: FORMAT_STRING`) are passed explicitly at the facade call site — this makes
  the parser contract auditable by reading the topic module method. What a facade
  method leaves behind when it fails partway through is decided in
  [ADR-0009](../../../docs/adr/0009-a-failed-operation-leaves-behind-whatever-the-caller-can-use.md): it leaves whatever the caller can use.

`Git::Commands::Base` provides default `#initialize(execution_context)` and `#call`.
Command classes that need non-zero successful exits declare
`allow_exit_status <Range>` with a rationale comment.

### Command-layer neutrality

Command classes are neutral, faithful representations of the git CLI. They declare
options via the DSL but never embed policy choices (output-control flags, editor
suppression, progress, verbose mode). The facade (`Git::Repository::*`) sets safe defaults
at each call site. Some defaults are **fixed** (not in `ALLOWED_OPTS` — rejected by
`assert_valid_opts!` before reaching the command); others are **overridable** (in
`ALLOWED_OPTS`, placed before the caller's `**opts` so the caller's value wins).
The execution layer (`GIT_EDITOR='true'`) is an unconditional safety net.

> **Anti-pattern:** `literal '--no-edit'`, `literal '--verbose'`,
> `literal '--no-progress'` inside a command class.
>
> **Correct pattern:** `flag_option :edit, negatable: true` in the command;
> `no_edit: true` passed from the facade call site.

### Validation Boundaries

This section is the authority on what command classes validate and what they delegate
to git. Skills that need the rule link here. Because multiple skills depend on this
section by link, editing it changes their meaning without touching their files —
after edits, rerun `bundle exec rake markdown:links` and audit the linking skills
with the [Reviewing Skills](../reviewing-skills/SKILL.md) skill.

Command classes use per-argument validation parameters (`required:`, `type:`,
`allow_nil:`, etc.) and operand format validation. They generally do **not** declare
cross-argument constraint methods (`conflicts`, `requires`, `requires_one_of`,
`requires_exactly_one_of`, `forbid_values`, `allowed_values`) — git is the single source
of truth for its own option semantics, subject only to the two exceptions defined under
[Exception criteria for constraint declarations](#exception-criteria-for-constraint-declarations).

| Validated by Commands | Mechanism |
| --- | --- |
| Unknown options | `validate_unsupported_options!` in Arguments DSL |
| Required options | `required: true` in Arguments DSL |
| Type checking | `type:` in Arguments DSL |
| Option-like operand rejection | Automatic for operands before `--`; `reject_option_like: true` for an operand after `--` that git reads as an option anyway |
| Array `grep` pattern elements | `Git::Commands::Grep.pattern_expression_arguments` allows only `-e` followed by a pattern, `--and`, `--or`, `--not`, `(` and `)`, requires at least one `-e`, and rejects `nil` and a trailing `-e` |

An operand after `--` needs `reject_option_like: true` when git hands it to another
git command, or parses it a second time, with no `--` before it. `git pull` passes its
repository and refspecs to an internal `git fetch` this way, so a value that starts
with `-` becomes a fetch option despite the `--` the command emits. Git cannot report
this error, because by then it has acted on the value as an option, so the check does
not duplicate a rule git enforces. The test that finds these operands is in
[Operands git reads as options after `--`](../command-implementation/REFERENCE.md#operands-git-reads-as-options-after---).

| Delegated to git (semantic) | Surfaced as |
| --- | --- |
| Option conflicts (`--soft` vs `--hard`) | `Git::FailedError` |
| Option dependencies (`--all-match` requires `--grep`) | `Git::FailedError` |
| At-least-one-of groups | `Git::FailedError` |
| Value-set membership | `Git::FailedError` |
| Forbidden value combinations | `Git::FailedError` |

The constraint DSL infrastructure (`conflicts`, `requires`, `requires_one_of`,
`requires_exactly_one_of`, `forbid_values`, `allowed_values`) remains available in
`Git::Commands::Arguments` and is kept intact, but command classes reach for it only
under the exception criteria below.

#### Exception criteria for constraint declarations

Two exceptions, each defined in its own subsection below, permit a constraint
declaration: the [argv-invisible exception](#the-argv-invisible-exception) and the
[silent-wrong-result exception](#the-silent-wrong-result-exception). Skills that
reference an individual exception link to it by these names and anchors.

##### The argv-invisible exception

The test: **does this argument appear in git's argv?**

- **Yes** (normal `flag_option`, `value_option`, etc.) — git can observe it and report
  the error, so do not declare a constraint.
- **No** — the argument is consumed entirely on the Ruby side and has no argv
  representation at all: `skip_cli: true` operands, `execution_option` entries, and
  anything else that never becomes a token git can see. Git has no mechanism to detect
  incompatibilities, so Ruby must enforce them with a constraint declaration.

This is about *presence in argv*, not about transformation. Every DSL entry transforms
something — `flag_option :force` turns `force: true` into `--force` — and those still
belong to the **Yes** branch, because `--force` reaches git and git can object to it.

The canonical case is `skip_cli: true` operands routed via stdin. `cat-file --batch`
commands declare both `conflicts :object, :batch_all_objects` and
`requires_one_of :object, :batch_all_objects`. `:object` is `skip_cli: true`, so it
reaches git over stdin rather than in argv — git does receive the object names, but it
has no argv token to reason about them with, and `--batch-all-objects` makes it discard
stdin unread. Both failure modes are therefore silent:

| Passed | What git does | Exit |
| --- | --- | --- |
| both | ignores stdin, dumps the entire object database | 0 |
| neither | reads nothing from stdin, emits nothing | 0 |

Neither is an error git can report, so Ruby must enforce those constraints.

The distinction matters when reasoning about a new command: `skip_cli: true` means
*absent from argv*, not *invisible to git*. A stdin-fed value git still reads is covered
by this exception because git cannot correlate it with the argv flags, not because git
never receives it.

`Git::Commands::Archive` is the other shape: it declares `conflicts :output, :out`
because `:out` is an `execution_option` naming a Ruby IO object to stream into. Only
`--output` reaches argv, so git cannot see that both were requested.

##### The silent-wrong-result exception

If a combination of **git-visible** arguments causes git to
**silently discard data or produce a wrong result** (no error, wrong answer), a
constraint declaration MAY be added with a code comment explaining why, a reference
to the git version(s) where the behavior was verified, and a test.

A flag that is invalid in the selected mode is still not this exception, whether
git rejects the combination loudly (delegation's normal case) or accepts the flag
and silently ignores it (a no-op produces no wrong answer). Delegate both.
`Git::Commands::CatFile::Raw` once declared
`requires_one_of :t, :s, when: :allow_unknown_type`, duplicating a check git
2.28-2.49 performs itself and git 2.50 removed along with the unknown-type
feature; the constraint was removed and the flag passed through until v6.0.0
removed the option — see the note in
[Command Implementation](../command-implementation/REFERENCE.md#options-completeness--consult-the-latest-version-docs-first).

#### Why the semantic checks are delegated

The decision and its rationale are recorded in
[ADR-0003](../../../docs/adr/0003-validation-of-git-semantics-is-delegated-to-git.md):
duplicated rules go stale under git's moving semantics, partial coverage creates a
false promise of safety, and a constraint violation is a programming error the
developer must fix whichever exception reports it.

The operational consequence: every *semantic* rejection in the delegated table
above surfaces the same way — `Git::FailedError` carrying git's actual message —
rather than as a mix of Ruby constraint errors and git rejections. The
per-argument checks in the first table still raise `ArgumentError`; the split is
between "this call is malformed" and "git says no", not between two arbitrary
error classes.

## Coding Standards

### Ruby Style

- `frozen_string_literal: true` at the top of every Ruby file
- Ruby 3.3.0+ idioms; keyword arguments for multi-parameter methods
- `private` keyword form (not `private :method_name`)
- Pattern matching for complex conditionals where appropriate

### Naming

| Kind | Convention | Example |
| --- | --- | --- |
| Class/Module | PascalCase | `Git::CommandLine` |
| Method/variable | snake_case | `current_branch` |
| Constant | UPPER_SNAKE_CASE | `VERSION` |
| Predicate | ends with `?` | `bare?` |
| Mutating method | ends with `!` | `reset!` |
| Parsed metadata struct (top-level `Git::`) | `*Info` suffix | `BranchInfo`, `TagInfo`, `StashInfo` |
| Mutating-operation outcome struct (top-level `Git::`) | `*Result` suffix | `BranchDeleteResult`, `TagDeleteResult` |

**Result class constraints:**

- `*Info` / `*Result` suffixes are reserved for top-level `Git::` data structs.
  Never apply them to `Git::Commands::*` classes — command classes are subprocess
  runners, not data structs, and a name like `Commands::Foo::BarInfo` misleads
  readers.
- Never name a sub-command class `Object` — it shadows Ruby's `::Object`.

### Code Organization

- Single-responsibility classes; one public class per file as a general rule
- Tightly-coupled helper classes may share a file
- Core code in `lib/git/`; command classes in `lib/git/commands/`

### Documentation

- YARD for all public methods: `@param`, `@return`, `@raise`, `@example`
- Use `@overload` with explicit keyword params when methods use `**`
- `@api private` on internal methods
- Document edge cases, platform differences, security considerations

## Design Philosophy

See [CONTRIBUTING.md](../../../CONTRIBUTING.md) for authoritative, complete guidelines.

**Summary:**

- **Lightweight wrapper** — minimal abstraction over `git` CLI
- **Principle of least surprise** — predictable, follows git conventions
- **Direct CLI mapping** — `git add` → `Git::Repository#add`; use prefix + suffix for
  multi-purpose commands (`#ls_files_untracked`, `#ls_files_staged`)
- **Parameter naming** mirrors long CLI options
- **Rich output objects** — translate git output to Ruby objects when useful to
  callers
- **No unnecessary extensions** — stay close to git's actual behavior

## Key Technical Details

### Error Hierarchy

This section is the authority on which errors the gem raises and how errors from
outside the gem are converted. The reason is recorded in
[ADR-0008](../../../docs/adr/0008-errors-from-outside-the-gem-are-converted-at-the-boundary-that-admits-them.md).

The gem raises only `ArgumentError` or errors that subclass `Git::Error`:

- `Git::Error` — base class for every runtime failure. `Git::GitExecuteError` is a
  deprecated alias of it, not a separate class
- `Git::CommandLineError` — git ran and did not succeed; carries the command, output,
  and status. Subclasses: `Git::FailedError` (non-zero exit), `Git::SignaledError`
  (killed by signal), `Git::TimeoutError` (exceeded timeout, subclass of
  `SignaledError`)
- `Git::ProcessIOError` — I/O with the git process failed
- `Git::UnexpectedResultError` — git output did not parse, or a command succeeded
  but the entry it should have produced is missing from the follow-up listing
- `Git::VersionError` — the installed git does not meet a version requirement
- `ArgumentError` — a caller mistake. Deliberately not a `Git::Error`, so a broad
  `rescue Git::Error` cannot hide a programming error. A deprecated call under the
  `raise` deprecation behavior raises `ActiveSupport::DeprecationException` for the
  same reason.

Converting errors from outside the gem:

- Any error a standard library or gem call can raise is converted at that call, to
  `ArgumentError` for a caller mistake or to `Git::Error` (or a subclass) otherwise,
  with the underlying error as `cause`. The class the library chose does not decide
  which one: a foreign `ArgumentError` is converted like any other class when the
  failure is not a caller mistake. No site is exempt because its failure is unlikely
  or because the caller chose the path.
- Wrap every call the gem initiates that can raise `SystemCallError` in
  `Git::SystemCallGuard.call`. The guard converts only that family; a call that can
  raise another class, such as `Zlib::Error`, needs its own rescue. Predicates such as
  `File.file?` do not raise and stay unwrapped. When the method yields to a caller's
  block, yield inside `guard.unguarded` so an error raised by the caller's code passes
  through unchanged.
- Parsers convert the `ArgumentError` from `Time.iso8601` to
  `Git::UnexpectedResultError`, because a malformed date in git's output is not a
  caller mistake. Subprocess errors are converted in `Git::CommandLine`; command
  classes do not convert them again.
- `Git::Deprecation.warn` is not a conversion site. Under the `raise` deprecation
  behavior it raises `ActiveSupport::DeprecationException`, which passes through
  unchanged because the caller configured that behavior.
- A site may recover instead of raise when it has a fallback. `tag_sha` reads the
  loose ref with a local `rescue SystemCallError` and falls through to
  `git show-ref`. Never swallow an exception silently.

### Path Handling

- Working-directory paths: relative to repo working directory
- `~` is expanded only in paths a `Git::Repository` is bound to (factory method paths,
  `with_working`, `with_index`, `set_working`, `set_index`) and in the `:chdir` of
  `Git.clone`; every other path, including `binary_path`, `git_ssh`, and the `Git.clone`
  source, is used as given
  ([ADR-0011](../../../docs/adr/0011-a-leading-tilde-is-expanded-only-in-a-path-a-repository-is-bound-to.md))
- In those same paths, a relative `gitdir:` pointer target, and the `archive` staging
  directory, `..` is removed as text, except directly after a symlink on Linux and
  macOS: there it steps out of the link's real target, and raises when the link can't
  be followed. Expand them with `Git::PathResolver.expand_path` or
  `Git::PathResolver.resolve_path`, never a bare `File.expand_path`
  ([ADR-0012](../../../docs/adr/0012-a-dot-dot-directly-after-a-symlink-follows-the-link.md))
- An external file is a file or directory whose path the caller passes to a ruby-git
  method, for git to read or write, such as a patch or a message file. A relative path
  to one is relative to the process working directory. Git may run in another directory
  or move to one, so a repository method always makes the path absolute with
  `Git::PathResolver.absolute_path`, never with `expand_path`
  ([ADR-0013](../../../docs/adr/0013-a-relative-path-to-an-external-file-is-relative-to-the-process-working-directory-at-the-time-of-the-call.md))
- Paths stored as `Pathname` objects on `Git::Repository`
- `Git::EscapedPath` for paths with special characters
- Handle Windows path separators; test with Unicode filenames

### Encoding

- Use `rchardet` for automatic encoding detection
- Handle UTF-8, ASCII, and platform-default encodings
- Be aware of binary vs. text mode differences on Windows

### Timeouts

- Global timeout configurable; per-command override available
- `Git::TimeoutError` is raised on expiry
- Built into `Git::CommandLine`; document implications in YARD

### Dependencies

Version constraints live in `git.gemspec`; do not restate them here.

- `activesupport` — utilities and deprecation handling
- `addressable` — URI parsing
- `process_executer` — subprocess execution with timeout
- `rchardet` — character encoding detection

## Compatibility

- **Minimum Ruby (language level):** 3.3.0
- **Supported Rubies:** MRI (macOS, Linux, Windows); JRuby and TruffleRuby on Linux from the earliest release whose Ruby compatibility target is at or above the MRI floor (the CI matrix pins the exact versions tested)
- **Minimum Git:** 2.43.0
- **Platforms:** macOS, Linux, Windows (JRuby/TruffleRuby officially supported on Linux only)
- Use `File.join` and forward slashes; avoid platform-specific paths in tests
- Windows has different path handling, file-system behavior, and line endings; JRuby on Windows is not supported
- Document git version requirements for features that need newer git
- Deprecating or removing public API follows the deprecation policy in
  [Breaking Change Analysis, Step 4](../breaking-change-analysis/SKILL.md#step-4-deprecation-policy);
  the user-facing statements are the README's
  [Deprecation policy](../../../README.md#deprecation-policy) and
  [Release support policy](../../../README.md#release-support-policy) subsections

## Performance

### Commands and subprocesses

- Commands execute with global or per-command configurable timeout
- Subprocess execution is handled by `Git::CommandLine`; do not shell out directly
- Clean up resources (file handles, temp files) after every operation
- Handle large repository operations efficiently

### Memory

- Lazy-load Git objects when possible; cache appropriately
- Stream large outputs rather than buffering everything
- Be mindful of memory with large diffs and logs

### Repository operations

- Minimize Git command executions; use batch operations where possible
- Cache Git objects when appropriate
- Consider performance implications of deep history traversal

## Implementation Notes

### Adding new commands

Follow the three-layer pattern: command class (CLI contract) → parser (output
transform) → `Git::Repository::*` facade method (orchestration + rich object). See
[Command Implementation](../command-implementation/SKILL.md).

### Working with paths

- Store as `Pathname`; use `Git::EscapedPath` for special chars
- Test with Unicode filenames and Windows separators

### Working with repository objects

- Handle missing/invalid objects gracefully
- Test with all object types (commits, trees, blobs, tags)

### Security

- Use `Git::CommandLine` for all command execution — it handles proper escaping
- Validate and sanitize user-supplied paths and arguments
- Document security implications in YARD
- Be aware of git hook execution risks
