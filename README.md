<!--
# @markup markdown
# @title README
-->

# The git gem

[![Gem Version](https://badge.fury.io/rb/git.svg)](https://badge.fury.io/rb/git)
[![Build Status](https://github.com/ruby-git/ruby-git/actions/workflows/continuous_integration.yml/badge.svg)](https://github.com/ruby-git/ruby-git/actions/workflows/continuous_integration.yml)
[![Documentation](https://img.shields.io/badge/Documentation-Latest-green)](https://rubydoc.info/gems/git/)
[![Change
Log](https://img.shields.io/badge/CHANGELOG-Latest-green)](https://rubydoc.info/gems/git/file/CHANGELOG.md)
[![Conventional
Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-%23FE5196?logo=conventionalcommits&logoColor=white)](https://conventionalcommits.org)
[![AI Policy](https://img.shields.io/badge/AI%20Policy-Doc-blue)](AI_POLICY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

- [Summary](#summary)
- [Install](#install)
- [Quick start](#quick-start)
- [Examples](#examples)
  - [Gem configuration](#gem-configuration)
  - [Git configuration](#git-configuration)
  - [Working with selected files](#working-with-selected-files)
  - [Execution guarantees](#execution-guarantees)
  - [Full API](#full-api)
- [Errors raised by this gem](#errors-raised-by-this-gem)
- [Specifying and handling timeouts](#specifying-and-handling-timeouts)
- [Deprecations](#deprecations)
- [Platform limitations](#platform-limitations)
  - [Regex metacharacters on Git for Windows](#regex-metacharacters-on-git-for-windows)
- [Project policies](#project-policies)
  - [Ruby version support policy](#ruby-version-support-policy)
  - [Git version support policy](#git-version-support-policy)
  - [Deprecation policy](#deprecation-policy)
  - [Release support policy](#release-support-policy)
- [Project announcements](#project-announcements)
  - [2026-10-28: v6.0.0 released](#2026-10-28-v600-released)
  - [2026-09-04: v5.x releases move to the 5.x branch](#2026-09-04-v5x-releases-move-to-the-5x-branch)
  - [2026-09-04: Retired branches deleted](#2026-09-04-retired-branches-deleted)
  - [2026-08-23: v5.x deprecations and the v6.0.0 roadmap](#2026-08-23-v5x-deprecations-and-the-v600-roadmap)
  - [2026-07-28: v5.0.0 released](#2026-07-28-v500-released)
  - [2026-01-07: AI policy introduced](#2026-01-07-ai-policy-introduced)
  - [2025-07-09: Architectural redesign](#2025-07-09-architectural-redesign)
  - [2025-07-07: We now use RuboCop](#2025-07-07-we-now-use-rubocop)
  - [2025-06-06: Default branch rename](#2025-06-06-default-branch-rename)
  - [2025-05-15: We've switched to Conventional Commits](#2025-05-15-weve-switched-to-conventional-commits)

## Summary

The [git gem](https://rubygems.org/gems/git) provides a Ruby interface to the `git`
command line.

Get a repository object by:

- opening an existing working copy with
  [Git.open](https://rubydoc.info/gems/git/Git#open-class_method)
- initializing a new repository with
  [Git.init](https://rubydoc.info/gems/git/Git#init-class_method)
- cloning a repository with
  [Git.clone](https://rubydoc.info/gems/git/Git#clone-class_method)

[Git::Repository](https://rubydoc.info/gems/git/Git/Repository) documents the
methods you can call on a repository object.

## Install

This gem is a wrapper around the `git` command line, so a `git` executable (version
2.43.0 or greater) must be installed and on your `PATH`. See the [Git version support
policy](#git-version-support-policy) for details.

Install the gem and add to the application's Gemfile by executing:

```shell
bundle add git
```

If you are not using bundler to manage dependencies, install the gem by executing:

```shell
gem install git
```

## Quick start

All functionality for this gem starts with the top-level
[`Git`](https://rubydoc.info/gems/git/Git) module. Use this module to run non-repo
scoped `git` commands such as `config`.

The `Git` module also has factory methods such as `open`, `clone`, and `init` which
return a [`Git::Repository`](https://rubydoc.info/gems/git/Git/Repository) object. Use
the `Git::Repository` object to run repo-specific `git` commands such as `add`,
`commit`, `push`, and `log`.

Clone, read status, and log:

```ruby
require 'git'

repo = Git.clone('https://github.com/ruby-git/ruby-git.git', 'ruby-git')
repo.status_info.changed.each_key { |path| puts "changed: #{path}" }
repo.log(5).execute.each { |c| puts c.message }
```

Open an existing repo and commit:

```ruby
require 'git'

repo = Git.open('/path/to/repo')
repo.add(all: true)
repo.commit('chore: update files')
repo.push
```

Initialize a new repo and make the first commit:

```ruby
require 'git'

repo = Git.init('my_project')
repo.add(all: true)
repo.commit('initial commit')
```

## Examples

These examples cover configuring the gem and git itself. For the full set of
repository operations, see [Full API](#full-api) below.

### Gem configuration

Configure the git gem:

```ruby
Git.configure do |config|
  config.binary_path = '/usr/local/bin/git'
  config.git_ssh = '/path/to/ssh-wrapper'
end

# or

Git.config.binary_path = '/usr/local/bin/git'
Git.config.git_ssh = '/path/to/ssh-wrapper'
```

The gem passes `git_ssh` to git as `GIT_SSH`, and git runs that value as a
program, not as a shell command, so put any `ssh` arguments in an executable
wrapper script:

```sh
#!/bin/sh
exec ssh -i /path/to/private_key "$@"
```

How SSH configuration is determined:

- If the API call does not specify `git_ssh`, the gem uses the global config
  (`Git.configure { |c| c.git_ssh = ... }`).
- If the call specifies `git_ssh: nil`, the gem unsets `GIT_SSH` for that
  instance, so git uses its default `ssh` command.
- If `git_ssh` is a non-empty string, the gem uses it for that instance instead of
  the global config.
- `GIT_SSH_COMMAND` in the environment and git's `core.sshCommand` setting take
  precedence over `GIT_SSH`, so either one overrides `git_ssh`, even `git_ssh: nil`.

You can also specify a custom SSH script on a per-repository basis:

```ruby
# Use a specific SSH wrapper for a single repository
git = Git.open('/path/to/repo', git_ssh: '/path/to/ssh-wrapper')

# Or when cloning
git = Git.clone('git@github.com:user/repo.git', 'local-dir',
                git_ssh: '/path/to/ssh-wrapper')

# Or when initializing
git = Git.init('new-repo', git_ssh: '/path/to/ssh-wrapper')
```

This matters in multi-threaded applications where different repositories need
different SSH credentials.

### Git configuration

Read and set `git` configuration values (via `git config`):

```ruby
# Global config (in ~/.gitconfig)
entries = Git.config_list(global: true)         # returns Array<Git::ConfigEntryInfo>
entry   = Git.config_get('user.email', global: true) # returns Git::ConfigEntryInfo or nil
email    = entry&.value                          # => "user@example.com" or nil
Git.config_set('user.email', 'user@example.com', global: true)

# Repository config
repo = Git.open('path/to/repo')
entries  = repo.config_list                     # returns Array<Git::ConfigEntryInfo>
entry    = repo.config_get('user.email')        # returns Git::ConfigEntryInfo or nil
email    = entry&.value                         # => "anotheruser@example.com" or nil
repo.config_set('user.email', 'anotheruser@example.com')
```

### Working with selected files

When generating files in an existing checkout, keep the paths relative to the
worktree root. Use a derived repository to pass git's global
`--literal-pathspecs` flag to each command in the block.

```ruby
repo = Git.open('/path/to/checkout')
paths = ['templates/page[1].html', 'docs/start here.md']

repo.with_literal_pathspecs do |literal|
  literal.add(paths) # Makes new files known to git
  literal.commit('Generate pages', only: true, pathspec: paths)
  entries = literal.ls_tree('HEAD', path: paths, recursive: true)
  puts entries['blob'].keys
end
```

Git commits the selected files **from the working tree**, including unstaged
edits to those files. Other staged changes stay in the index. Check for user
edits to the selected paths before writing them. A directory still selects its
contents. To unstage selected files while keeping their working copies, use
`repo.with_literal_pathspecs { |r| r.reset('HEAD', pathspec: paths) }`.
Commit and reset reject an empty `pathspec:` list.

To integrate a branch already present in the destination repository, pass the
merge options after the optional message argument.

```ruby
begin
  repo.merge('generated', nil, ff_only: true, no_overwrite_ignore: true)
rescue Git::FailedError => error
  result = error.result
  warn result.stderr
  warn result.stdout
  warn "git merge exited with #{result.status.exitstatus}"
  raise
end
```

For independent histories, explicitly opt in with
`repo.merge('import', nil, allow_unrelated_histories: true, no_overwrite_ignore: true)`.
Use `strategy_option: %w[renormalize ignore-space-change]` to pass repeated
`-X` values. To stop before creating a merge commit, combine `no_ff: true`
and `no_commit: true`. A fast-forward alone creates no merge commit to pause.
Ignored-file protection applies to the merge itself. Separate checkouts in
`merge_into` are outside that protection. Conflicts can leave a merge in progress.

### Execution guarantees

`Git.open(dir)` binds child processes to the checkout. Use
`Git.open(dir, index: index_path)` or `repo.with_index(index_path) { |r| ... }`
for a separate index. The gem sets or clears `GIT_DIR`, `GIT_WORK_TREE` and
`GIT_INDEX_FILE` for child processes and clears inherited `GIT_COMMON_DIR` and
`GIT_OBJECT_DIRECTORY` so git locates refs and object storage itself. This also
affects callers relying on inherited custom object storage. Other environment
settings, git configuration and hooks can still affect execution.

On a failed command, use `error.result` as above for separate output streams
and the native exit status. Successful facade calls return method-specific
values. For status paths, `repo.status_info.untracked.keys` and
`repo.status_info.changed.keys` use git's NUL-delimited porcelain v2 records,
so a newline inside a filename does not split it into two records.

The public facade has no general child environment override, successful command
result capture, or raw NUL-delimited byte output. Parsed paths can undergo
encoding normalization. The execution context is private.

### Full API

The quick start and the configuration sections above cover the most common setup.
The [`Git::Repository`](https://rubydoc.info/gems/git/Git/Repository) reference
covers everything else: reading history, diffs, branches, remotes, worktrees,
staging, and low-level index and tree work. It documents every method and the object
type each one returns (such as `Git::Log`, `Git::Object::Commit`, `Git::Diff`,
`Git::BranchInfo`, and `Git::WorktreeInfo`), so you can follow the links from a method
to the full API of its result.

## Errors raised by this gem

The git gem raises only `ArgumentError` or errors that subclass `Git::Error`.

Rescue `Git::Error` to catch any runtime error raised by this gem, unless you need
more specific error handling.

```ruby
begin
  # some git operation
rescue Git::Error => e
  puts "An error occurred: #{e.message}"
end
```

Operating system errors from the gem's own filesystem operations, such as reading
a `.git` pointer file or creating a temporary file, are raised as `Git::Error`.
The original `SystemCallError` is available through `cause`:

```ruby
begin
  repo = Git.open('/path/to/repo')
rescue Git::Error => e
  puts e.cause.class if e.cause.is_a?(SystemCallError) #=> Errno::EACCES
end
```

The promise covers errors the gem raises from its own operations. Two things pass
through unchanged. An error raised by a block your code passes to a method such as
`chdir` or `with_temp_working` is your error, and the gem does not relabel it. And
with the `raise` behavior described under [Deprecation policy](#deprecation-policy), a
deprecated call raises `ActiveSupport::DeprecationException`, which is intentionally
not a `Git::Error` so a broad rescue cannot hide a deprecation your code opted to
treat as fatal.

See [`Git::Error`](https://rubydoc.info/gems/git/Git/Error) for more information.

## Specifying and handling timeouts

Set a timeout for git command line operations either globally or per method call for
methods that accept a `:timeout` parameter.

The timeout is the number of seconds a `git` command may run before the gem sends
it `SIGKILL`. It must be a real, non-negative `Numeric`. When a command times out,
the gem kills it and raises `Git::TimeoutError`, which derives from
`Git::SignaledError` and `Git::Error`. The gem may hang if the `git` command does
not terminate after receiving `SIGKILL`.

If the timeout value is `0` or `nil`, no timeout is enforced.

If a method accepts a `:timeout` parameter and receives a non-nil value, that value
overrides the global timeout. In this context, a value of `nil`, which is usually
the default, uses the global timeout value, and a value of `0` turns off timeout
enforcement for that method call no matter what the global value is.

To set a global timeout, use the `Git.config` object:

```ruby
Git.config.timeout = nil # a value of nil or 0 means no timeout is enforced
Git.config.timeout = 1.5 # can be any real, non-negative Numeric interpreted as number of seconds
```

The global timeout can be overridden for a specific method if the method accepts a
`:timeout` parameter:

```ruby
repo_url = 'https://github.com/ruby-git/ruby-git.git'
Git.clone(repo_url) # Use the global timeout value
Git.clone(repo_url, timeout: nil) # Also uses the global timeout value
Git.clone(repo_url, timeout: 0) # Do not enforce a timeout
Git.clone(repo_url, timeout: 10.5)  # Timeout after 10.5 seconds raising Git::TimeoutError
```

If the command takes too long, the gem raises `Git::TimeoutError`:

```ruby
begin
  Git.clone(repo_url, timeout: 10)
rescue Git::TimeoutError => e
  e.result.tap do |r|
    r.class #=> Git::CommandLine::Result
    r.status #=> #<Process::Status: pid 62173 SIGKILL (signal 9)>
    r.status.timed_out? #=> true
    r.git_cmd # The git command ran as an array of strings
    r.stdout # The command's output to stdout until it was terminated
    r.stderr # The command's output to stderr until it was terminated
  end
end
```

## Deprecations

This gem uses ActiveSupport's deprecation mechanism to report deprecation warnings.

You can silence deprecation warnings by adding this line to your source code:

```ruby
Git::Deprecation.behavior = :silence
```

Or by setting this environment variable before loading the gem:

```sh
GIT_DEPRECATION_BEHAVIOR=silence
```

Accepted environment variable values are the behavior names supported by your
installed ActiveSupport version.

A deprecated method warns on every call, so a call site inside a loop produces one
warning per iteration. The gem does not deduplicate warnings. To quiet one call site
without hiding other deprecations, wrap it in `Git::Deprecation.silence`:

```ruby
Git::Deprecation.silence { repo.set_index(index_file) }
```

Prefer this over setting the behavior to `silence` globally, which also hides the
warnings for deprecations added in later releases.

If `GIT_DEPRECATION_BEHAVIOR` is set to an unsupported value, loading the gem
raises `ArgumentError` with the accepted behavior names.

See [the Active Support Deprecation
documentation](https://api.rubyonrails.org/classes/ActiveSupport/Deprecation.html)
for more details.

Before upgrading the git gem to the next major version, follow the upgrade procedure
in [UPGRADING.md](UPGRADING.md#upgrading-to-v6x). It turns the warnings into errors so
that you cannot miss one.

For the full list of deprecated methods and their replacements, see
[UPGRADING.md](UPGRADING.md).

## Platform limitations

### Regex metacharacters on Git for Windows

On Git for Windows, git's regex engine matches **bytes** rather than characters. A
metacharacter such as `.`, or a POSIX character class such as `[[:alpha:]]`, therefore
never matches a whole multi-byte character. The same call matches on Linux and macOS.

The failure is silent. Nothing raises, and the result is indistinguishable from a
pattern that genuinely does not occur:

```ruby
# File content, commit message, and config value are all 'ÄPFEL sind gut'.
# 'Ä' is two bytes in UTF-8 (C3 84), so '.' has to match both to match the character.

repo.grep('^.PFEL')                              # => {} on Windows, matches elsewhere
repo.log.grep('^.PFEL').execute.size             # =>  0 on Windows, 1 elsewhere
repo.config_get_all('test.desc', '^.PFEL')       # => [] on Windows, matches elsewhere
```

This is a property of the regex engine git bundles on that platform, not something the
gem sets. It is unaffected by the locale: the behavior is identical under `en_US.UTF-8`,
`C.UTF-8`, `C`, and with no `LC_ALL` set at all. Literal (metacharacter-free) patterns
and case-insensitive matching are unaffected on every platform.

**Workaround.** Perl-compatible regular expressions do match characters on Git for
Windows, so the methods that can reach a PCRE engine accept an opt-in selector:

```ruby
repo.grep('^.PFEL', nil, perl_regexp: true)      # matches on every platform
repo.log.perl_regexp.grep('^.PFEL').execute      # matches on every platform
repo.full_log_commits(grep: '^.PFEL', perl_regexp: true)
```

Two caveats:

- **PCRE is a different dialect.** Git's other modes are POSIX basic regular
  expressions (the default) and POSIX extended regular expressions (selected
  explicitly). Selecting PCRE is a deliberate choice by the caller, so the gem does
  not substitute it automatically based on the host.
- **PCRE must be compiled in.** Git for Windows and the mainstream Linux and macOS
  packages ship it, but git built without `USE_LIBPCRE` fails with `cannot use
  Perl-compatible regexes...`.

**There is no workaround for `git config` value patterns.** They are POSIX extended
regular expressions with no PCRE mode, so `config_get`, `config_get_all`,
`config_get_regexp`, `config_replace_all`, `config_unset`, and `config_unset_all` cannot
match a metacharacter against a non-ASCII character on Git for Windows. Match on ASCII
text or an exact value instead.

`config_replace_all` deserves particular care, because there the failure is worse than
an empty result. When the value pattern selects nothing, `git config --replace-all`
*adds* the new value as an additional entry rather than replacing one, and exits zero:

```ruby
# Existing value of test.desc is 'ÄPFEL sind gut'
repo.config_replace_all('test.desc', 'NEW', '^.PFEL')

repo.config_get_all('test.desc').map(&:value)
# => ["NEW"]                     elsewhere, replaced as intended
# => ["ÄPFEL sind gut", "NEW"]   on Windows, original kept and duplicate added
```

So a replace can silently leave the original value in place and add a second entry beside
it. Confirm with `config_get_all` when the key must end up single-valued.

## Project policies

These documents set expectations for behavior, contribution workflows, AI-assisted
changes, decision making, maintainer roles, and licensing. Please review them before
opening issues or pull requests.

| Document | Description |
| -------- | ----------- |
| [CODE_OF_CONDUCT](CODE_OF_CONDUCT.md) | We follow the Ruby community Code of Conduct; expect respectful, harassment-free participation and report concerns to maintainers. |
| [CONTRIBUTING](CONTRIBUTING.md) | How to report issues, submit PRs with Conventional Commits, meet coding/testing standards, and follow the Code of Conduct. |
| [AI_POLICY](AI_POLICY.md) | AI-assisted contributions are welcome. Contributors are expected to read and apply the AI Policy, and ensure any AI-assisted work meets our quality, security, and licensing standards. |
| [SECURITY](SECURITY.md) | Security fixes are released only for supported release series. How to report a vulnerability privately. |
| [Ruby version support policy](#ruby-version-support-policy) | Supported Ruby runtimes and platforms; bump decisions and CI coverage expectations. |
| [Git version support policy](#git-version-support-policy) | Minimum supported git version and how version bumps are communicated and enforced. |
| [Deprecation policy](#deprecation-policy) | When an API may be removed, what a deprecation warning says, and how to upgrade across a major version. |
| [Release support policy](#release-support-policy) | Which branch releases what, and how long each major series is supported. |
| [GOVERNANCE](GOVERNANCE.md) | Principles-first governance defining maintainer/project lead roles, least-privilege access, consensus/majority decisions, and nomination/emeritus steps. |
| [MAINTAINERS](MAINTAINERS.md) | Lists active maintainers (Project Lead noted) and emeritus alumni with links; see governance for role scope. |
| [LICENSE](LICENSE) | MIT License terms for using, modifying, and redistributing this project. |

### Ruby version support policy

This gem is expected to function correctly on:

- All [non-EOL versions](https://www.ruby-lang.org/en/downloads/branches/) of the MRI
  Ruby on Mac, Linux, and Windows
- JRuby and TruffleRuby on Linux, starting from the earliest release whose Ruby
  compatibility target is at or above the oldest supported MRI version, unless a
  newer release is otherwise needed (for example, when a release does not
  implement a feature the gem depends on)

Consult the CI build matrix in
[`.github/workflows/continuous_integration.yml`](.github/workflows/continuous_integration.yml)
for the exact JRuby and TruffleRuby versions tested. Newer releases of each engine
are expected to work but are not tested.

Because the JRuby and TruffleRuby floors derive from the MRI floor, they move
whenever the oldest supported MRI version changes.

This project intends to support the latest version of JRuby on Windows once
the [process_executer](https://github.com/main-branch/process_executer) gem properly
supports subprocess status reporting on JRuby for Windows (see
[main-branch/process_executer#156](https://github.com/main-branch/process_executer/issues/156)).

### Git version support policy

This gem requires git 2.43.0 or later, as the gemspec declares. The floor weighs the
git features the gem depends on, the systems users still run, and the git versions
CI can test.

Git 2.43.0 was released on November 20, 2023. The gem may work with an older git,
but the project does not test or support versions before 2.43.0. Users on an older
git should upgrade to at least 2.43.0.

A later major or minor release may raise the floor when the gem adopts a newer git
feature or when keeping compatibility with an old git becomes impractical. The
CHANGELOG and release notes document each such change.

### Deprecation policy

This gem removes an API only in a major release, and only after a normal release
deprecated it with a runtime warning and documented its replacement in
[UPGRADING.md](UPGRADING.md). A normal release is one that is not a pre-release. The
warning names the major release that removes the API once that is decided. Until then
it says the API will be removed in a future major release.

The recommended way to upgrade across a major version:

1. Upgrade to the latest release of the major series you are on.
2. Set `GIT_DEPRECATION_BEHAVIOR=raise` (or `Git::Deprecation.behavior = :raise`) in
   your test suite and, if possible, staging.
3. Fix each deprecation using the entries in [UPGRADING.md](UPGRADING.md) until the
   suite is clean.
4. Work through the changes that a clean run does not catch, listed in that major's
   section of [UPGRADING.md](UPGRADING.md).
5. Upgrade to the next major release.

Because every deprecation warning is present in the last release of a major series,
steps 2 and 3 find every call to a deprecated API. A major release may also change a
behavior that had no deprecation path, such as the return type of a method that
keeps its name; step 4 covers those. The version-specific steps are in
[UPGRADING.md](UPGRADING.md#upgrading-to-v6x). See [Deprecations](#deprecations)
for how to configure the warnings.

### Release support policy

All development happens on `main`, which releases the next version of the gem,
including the next major version. `main` releases the v6.x series; every v5.x release
is cut from `5.x`.

Each supported previous major series is maintained on a branch named for that
series, currently `5.x`. A maintenance branch receives bug fixes and security fixes,
and backward-compatible features at the maintainers' discretion. Fixes land on `main`
first and are backported, except a fix for a problem that exists only in a
maintenance branch, which targets that branch directly.

Support for a major series ends when the second major after it is released. v4.x
support ended when v6.0.0 shipped, and v5.x is supported until v7.0.0 ships.

A problem that appears only in a SHA-256 repository is a bug, because the gem returns
a wrong result there where a caller expects a correct one or an error. It is fixed on
`main`. The fix is backported to a maintenance branch only when it is backward
compatible and needs no other change that the branch lacks. A maintenance branch's CI
does not run the integration specs against SHA-256 repositories, so the branch may
have problems there that `main` has fixed. Use the latest major series with a SHA-256
repository.

## Project announcements

### 2026-10-28: v6.0.0 released

On October 28, 2026, we released v6.0.0. It removes the APIs that v5.x deprecated,
except `Git::GitExecuteError`, which still warns. It raises the minimum Ruby version
to 3.3 and the minimum git version to 2.43.0, requires addressable 2.9.x and
activesupport 7.0.9 or later, and changes a few behaviors that had no deprecation
path. [Upgrading to v6.x](UPGRADING.md#upgrading-to-v6x) is the migration guide.
Start with its "Before you upgrade" steps, and read [Changes the deprecation run does
not catch or does not explain](UPGRADING.md#changes-the-deprecation-run-does-not-catch-or-does-not-explain)
even if your test suite is already free of deprecation warnings.

Support for v4.x ended with this release, per the
[Release support policy](#release-support-policy). v5.x continues to receive bug fixes
and security fixes from the `5.x` branch until v7.0.0 ships, and the next major release
from `main` is v7.0.0.

### 2026-09-04: v5.x releases move to the `5.x` branch

On September 4, 2026, we created the `5.x` branch from v5.4.1. Every further v5.x
release is cut from that branch, and the next release from `main` is v6.0.0. Nothing
changes for users of the gem: v5.x continues to receive bug fixes and security fixes
per the [Release support policy](#release-support-policy), and v4.x is supported
until v6.0.0 ships.

For contributors, fixes still land on `main` first and are backported to `5.x`. A fix
for a problem that exists only in v5.x targets `5.x` directly. See the
[branch strategy](CONTRIBUTING.md#branch-strategy) and
[issue #1717](https://github.com/ruby-git/ruby-git/issues/1717), the v6.0.0 roadmap.

### 2026-09-04: Retired branches deleted

On September 4, 2026, we deleted the `v1` and `master` branches. Neither had a
purpose: support for v1.x ended when v3.0.0 shipped, per the
[Release support policy](#release-support-policy), and `master` was the pre-rename
default branch, frozen since the rename to `main` on 2025-06-06. Every v1.x release
remains available as a tag, so nothing released was lost.

The branches that remain are the ones the release support policy describes: `main`
releases the next version, `4.x` maintains the v4.x series, and `5.x` maintains the
v5.x series. See [issue #1786](https://github.com/ruby-git/ruby-git/issues/1786) for
the details.

### 2026-08-23: v5.x deprecations and the v6.0.0 roadmap

The v6.0.0 plan is public. The remaining ActiveRecord-style
classes (`Git::Branch`, `Git::Remote`, `Git::Stash`, `Git::Worktree`,
`Git::Object::Tag`, `Git::Status`, `Git::Author`, and their collections) will be
deprecated during the v5.x series in favor of the immutable `*Info` value-object
APIs. v6.0.0 will remove each deprecated class once a normal v5.x release has carried
its deprecation warning and UPGRADING.md entry, per the
[Deprecation policy](#deprecation-policy). v6.0.0 will not ship until every planned
deprecation has shipped that way. v6.0.0 also raises the version floors to git 2.43.0
and Ruby 3.3.

[Issue #1717](https://github.com/ruby-git/ruby-git/issues/1717) is the roadmap
and tracks scope, order, and status. If your code uses the classes above, you can
start migrating now. Each deprecation names its replacement, and
[UPGRADING.md](UPGRADING.md) carries the migration guide as releases ship.

### 2026-07-28: v5.0.0 released

We have published [`git v5.0.0`](https://rubygems.org/gems/git/versions/5.0.0), the
first stable release of the v5.x series, after five public beta releases in June and
July 2026.

v5.0.0 is a major release with breaking changes. See
[UPGRADING.md](UPGRADING.md) for the complete migration guide.

To install:

```ruby
gem 'git', '~> 5.0'
```

Or:

```sh
gem install git
```

Most v4.x code requires no changes. Compatibility shims keep the old API working
while emitting deprecation warnings that tell you what to migrate before v6.0.0.

### 2026-01-07: AI policy introduced

We have adopted an [AI Policy](AI_POLICY.md) that sets expectations for
AI-assisted contributions. Read it before opening a PR. It asks that you understand
every change you submit, that the work meets the project's quality bar, and that it
respects licensing requirements.

The policy states principles rather than a checklist, so it is short to read and
still sets clear expectations.

### 2025-07-09: Architectural redesign

On this date we announced an architectural redesign of the git gem. The architecture
at the time was difficult to maintain and change. The redesign replaced it with a
three-layer structure of commands, parsers, and a `Git::Repository` facade, which is
easier to test because each layer can be exercised on its own.

The redesign shipped in v5.0.0 and is complete. `Git::Base` and `Git::Lib` are
gone, along with the `g.lib` accessor. See [UPGRADING.md](UPGRADING.md) for what
changed and how to migrate.

The three documents written to plan it are kept as a historical record in
[`archive/v5-redesign/`](archive/v5-redesign/). They describe the state of the code
before and during the migration and are not current policy. The standards that apply
to new code live in [`.github/skills/`](.github/skills/).

1. [Analysis of the Current Architecture](archive/v5-redesign/1_architecture_existing.md):
   a breakdown of the v4.x design and its challenges.
2. [The Proposed Redesign](archive/v5-redesign/2_architecture_redesign.md): an overview
   of the three-layer architecture.
3. [Implementation Plan](archive/v5-redesign/3_architecture_implementation.md): the
   step-by-step plan that was followed.

### 2025-07-07: We now use RuboCop

The `ruby-git` project has adopted [RuboCop](https://rubocop.org/) as its static
code analyzer and formatter so that contributions share one style. All new
contributions must follow the style rules the project's RuboCop configuration
enforces.

Run RuboCop from the project's Rakefile:

```shell
rake rubocop
```

RuboCop also runs as part of the default rake task, which our continuous integration
workflow runs.

PRs with RuboCop offenses will not be merged. In rare cases, it might be acceptable
to disable a RuboCop check for the most limited scope possible.

If you have a problem fixing a RuboCop offense, don't be afraid to ask a
contributor.

### 2025-06-06: Default branch rename

On June 6, 2025, we renamed the default branch from `master` to `main`.

Instructions for renaming your local or forked branch to match are in the gist
[Default Branch Name
Change](https://gist.github.com/jcouball/580a10e395f7fdfaaa4297bbe816cc7d).

### 2025-05-15: We've switched to Conventional Commits

The `ruby-git` project has adopted the [Conventional Commits
standard](https://www.conventionalcommits.org/en/v1.0.0/) for all commit messages.
This enables automated changelog generation and is a step toward continuous
delivery.

All commits to this repository must follow the Conventional Commits standard.
Commits that do not follow it will fail the CI build, and PRs that include them will
not be merged.

To validate your commit messages locally before pushing them to GitHub, install the
git `commit-msg` hook by running `bin/setup` in the project root.

Read more about this change in the [Commit Message Guidelines section of
CONTRIBUTING.md](CONTRIBUTING.md#commit-message-guidelines).
