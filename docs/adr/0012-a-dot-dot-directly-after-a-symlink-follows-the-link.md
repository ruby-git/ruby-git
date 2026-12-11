# A `..` directly after a symlink follows the link

This record supersedes part 3 of
[ADR-0010](0010-a-repository-locating-path-means-what-it-would-mean-at-a-shell-prompt.md),
where it says the `..` normalization is lexical. The rest of ADR-0010 stands.

In a path a `Git::Repository` is bound to, a `..` that comes directly after a symlink
means what it means to the operating system. The rule has two parts, and it applies on
Linux and macOS.

1. **A `..` directly after a symlink to a directory steps out of the link's real
   target.** With `a/link` pointing at `a/real/nested`, `Git.open('a/link/../repo')`
   opens `a/real/repo`, the repository `git -C a/link/../repo` opens.
2. **A `..` directly after a symlink that can't be followed raises.** That covers a
   dangling link, a looping link, a link to a file, and a link whose target can't be
   reached or searched.

Every other `..` is removed as text, as `File.expand_path` does. That includes a `..`
after a plain directory, a missing name, or a plain file, so
`Git.open('nosuch/../repo')` still opens `repo` and `Git.init('a/../b')` still creates
only `b`. Only the name directly before a `..` is examined: `link/sub/..` is `link`,
and a path with no `..` is not examined at all.

The rule covers the paths given to the factory methods, including `:repository`,
`:index`, and `:chdir`; the paths given to `set_working`, `with_working`, `set_index`,
and `with_index`; a relative target in a `gitdir:` pointer file; and the directory
`archive` stages its output in.

## Why part 1 is a bug fix

ADR-0010 said `File.expand_path` "does what the shell plus git would do". That was
wrong for this case. `git -C`, and every file read and write, follow the symlink
before applying the `..`. So for one string the gem acted on a different existing
directory than git and Ruby's `File` calls did: a caller could write a file through
the path, open a repository through the same path, and find the file missing from it.
That is the criterion for shipping this in a v6.x release although `UPGRADING.md`
documented the lexical result for v6.0.0.

The fix makes some working calls raise. With `current` linked to `releases/20261101`,
`Git.open('current/../shared/repo')` opened `shared/repo` and now raises, because
`releases/shared/repo` doesn't exist. git and Ruby's `File` calls already fail on that
string, so a path that worked only because the gem dropped `link/..` from the text was
never one they agreed on.

bash `cd a/link/..` goes where `File.expand_path` goes, so the gem no longer matches
`cd` when a link is written in the path. `cd` and `git -C` already disagree there, and
the gem follows the one that names the repository.

## Why part 2 raises

Part 2 does not meet the criterion above: with a broken link the gem succeeded by text
where git failed, and no second directory was involved. It has its own reason. A link
that exists shows the caller meant its target. If a broken link fell back to the
lexical result, the same string would open one repository while the link was up and
another while it was down, and `Git.clone` through the link of an unmounted volume
would land on the local disk.

A link that has been deleted is a missing name, so `link/../repo` then resolves as
text. That gap is known and is left for issue 1997.

## What stays lexical

A missing name or a plain file before `..` stays lexical, and `Git.init('a/../b')`
still creates only `b`. In those cases the gem succeeds where git and the operating
system fail, or creates less than git does. No second directory is involved, so they
don't meet the criterion, and issue 1997 decides them for v7.0.0.

`Pathname#+`, `Pathname#join`, and a caller's own `File.expand_path` remove `name/..`
before the gem sees the path, so those paths stay lexical.
`Git.open(File.expand_path(path))` keeps the old meaning.

On Windows the operating system and git apply `..` by text, through symlinks and
junctions alike, so every path keeps `File.expand_path` there and nothing changes.

## Exception classes

Each call site keeps the class it already raises for a path that can't be used
([ADR-0008](0008-errors-from-outside-the-gem-are-converted-at-the-boundary-that-admits-them.md)),
so no existing `rescue` stops matching.

| Site | Class | Reason |
| --- | --- | --- |
| Factory paths, `set_working`, `with_working`, `set_index`, `with_index` | `ArgumentError`, with the operating system's error as `cause` | `Git.open`, `set_working`, and `set_index` already raise it for a path that doesn't exist |
| `archive` | `Git::Error` | `archive` already raises it when the output can't be written |
| `gitdir:` pointer target | `Git::Error` | The path comes from file content, so it isn't a caller mistake |

A broken link is filesystem state and not a caller mistake, but so is the missing path
`Git.open` raises `ArgumentError` for, and one class for both is easier to predict
than a finer split.

## Considered options

Following only the one link with a `readlink` walk, so that the components before it
stay as written, was rejected. The gem resolves the link with `File.realpath`, which
resolves every symlink before it too, so the result is physical up to a link that
comes directly before `..`: on macOS, `/tmp/x/link/../repo` comes back under
`/private/tmp`. Keeping the earlier components means the gem walks paths itself, with
loop detection and relative link targets. Issue 1997 weighs that cost for v7.0.0.

Backporting to `5.x` was rejected, although `Git.open` there expands paths the same
way. The fix makes some working calls raise, so it isn't strictly backward-compatible.
v6.x takes it because `UPGRADING.md` documented the lexical result for v6.0.0 and that
needed correcting. `5.x` documents neither behavior, and no caller has reported it.

`Git.init` on `5.x` behaves differently from v6.x for this path. It hands the target to
git as given, so `Git.init('a/link/../new')` creates `a/real/new`, where `git init`
does, and then raises `Git::Error`: it opens the result through the lexical path
`a/new`, which doesn't exist. v6.x expands the target before git sees it, so the call
succeeds and creates `a/new`. For `Git.init`, this fix restores the placement v5.x had
and makes the call succeed there for the first time. The raise on `5.x` is a bug of its
own that this decision leaves in place: it fails with an error and creates nothing in
the wrong directory, and no caller has reported it.
