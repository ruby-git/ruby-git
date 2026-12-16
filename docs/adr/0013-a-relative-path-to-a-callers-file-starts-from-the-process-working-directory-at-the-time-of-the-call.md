# A relative path to a caller's file starts from the process working directory at the time of the call

A caller's file is an ordinary file whose path the caller passes to a ruby-git method,
for git to read or write. Examples are a patch, a tag message file, and a file that
lists pathspecs. To tell a path to a caller's file from the other paths a caller gives,
ask whether the path would still make sense if the file had nothing to do with the
repository. A patch in a downloads directory passes this test. `lib/git.rb` given to
`add` does not.

A relative path to a caller's file starts from the process working directory at the time
of the call, whatever directory git runs in or moves to. Where git would look elsewhere,
ruby-git makes the path absolute before git sees it, using
`Git::PathResolver.absolute_path`.

Two cases need care.

- **A path that contains `..`** means what it means to the operating system. On Linux and
  macOS, `..` follows a symlink directly before it, the result
  [ADR-0012](0012-a-dot-dot-directly-after-a-symlink-follows-the-link.md) gives for the
  paths a repository is bound to. On Windows, `..` is removed as text, as Windows itself
  does.
- **`-` in a method that accepts it as standard input** goes to git unchanged.
  `absolute_path` does not check for `-`, so the method does.

## Why the path is not left to git

Passing the path to git as given was rejected, because git can look for the file in
another directory. That happens in two ways.

- **ruby-git starts git in another directory.** `apply` and `apply_mail` have to start
  git in the working tree, because `git apply` started in a subdirectory of the working
  tree skips the files outside that subdirectory.
- **Git changes directory itself.** When they are started outside the working tree, some
  commands move into it before they open the file. In git 2.56.1, `git commit -F`,
  `git merge -F`, and `git stash push --pathspec-from-file` do this, and `git tag -F`
  does not.

A command that changes directory is easy to miss. A relative path still names the right
file when the caller is in the working tree or one of its subdirectories. When the caller
is outside the working tree, git either fails or uses a file of the same name in the
working tree without an error.

## Why changing `apply` and `apply_mail` is a bug fix

`apply` and `apply_mail` checked `File.exist?` from the process working directory, then
had git read the same path from the working tree. When a relative path named a different
file in each directory, the check found one file and git applied the other. v4.x ran git
in the process working directory, so the check and git always used the same file.

A caller with the same patch name in both directories now gets the patch in the process
working directory. No exception class changes. Calls that raised `Git::FailedError`
because git found no patch now succeed.

## What the rule does not cover

- The paths a repository is bound to, which ADR-0010 and ADR-0012 cover.
- The directories given to the worktree methods, which locate a working tree.
- Pathspecs, such as the arguments of `add`, `rm`, and `checkout`. They name files in
  the repository.
- The options of `Git.clone`. When the caller gives `:chdir`, a relative path is relative
  to that directory.
- The output file of `archive`, which Ruby writes and git never sees.
- The classes under `Git::Commands`. They pass paths to git unchanged, and the facade
  method that calls them applies the rule.

## Considered options

Limiting the rule to patches was rejected. The same mistake is possible with any caller's
file, and whoever added the next method that accepts one would have to work out the rule
again.

Resolving the path against the working tree, as git does for a pathspec, was rejected. A
caller's file often lives outside the repository, and v4.x never looked for a patch in
the working tree.

Two more options were rejected for `apply` and `apply_mail`.

- **Giving git the patch on standard input.** This avoids every path question and works
  for `git apply`, but not for `git am`. `git am` reads a Maildir only by path. Given a
  Maildir on standard input on Linux or macOS, it exits 0 and applies nothing. It also
  detects hg and StGit patches only by path, so an hg patch on standard input fails and
  leaves an `am` session open.
- **Running git in the process working directory.** From outside the working tree,
  `git apply` and `git am` fail. From a subdirectory, `git apply` exits 0 and skips every
  file outside that subdirectory.
