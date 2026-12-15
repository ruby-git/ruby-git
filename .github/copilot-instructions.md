# GitHub Copilot Instructions for ruby-git

## Project Overview

A Ruby gem providing an interface to Git repositories by wrapping system calls to the
`git` CLI.

Read the "Project Context" skill (`.github/skills/project-context/SKILL.md`) for
design philosophy, technical details, and compatibility requirements.

Durable decisions (design, policy, process) are recorded as ADRs in `docs/adr/`.
Read the ADRs covering an area before changing it, and flag any contradiction
between a change and an ADR rather than silently overriding the decision.

This project enforces Conventional Commits. See `.commitlintrc.yml` for allowed types
and scopes. Never use `#` in the commit message body. Doing so will cause
commitlint to incorrectly parse the commit message body as a footer. If you need to
refer to an issue in the body, use `issue 999` instead of `issue #999`. It is still
fine to use `#` in footer values such as `Closes: #999` or `Refs: #999`.

## Terminology & Writing Style

- Use American English.
- **Version strings:** Use `vN.x` for major series compatibility (e.g., `v4.x`) and
  `vN.0.0` for specific releases (e.g., `v5.0.0`). Never use the ambiguous `vN.0`.
- **RuboCop:** Use `RuboCop` for prose and `rubocop` for CLI or gem names. Never use
  `Rubocop`.

## Worktrees

After creating a git worktree, run `.github/hooks/run-bin-setup-once.sh <worktree>`
from the checkout you are working in, before doing anything else in the new worktree.
It runs `bin/setup` there and points the worktree at its own commit hooks. Without it
the worktree has no gems and no commit-hook tooling, and a commit in a `5.x` worktree
fails in the `commit-msg` hook from `main`.

## Branch & PR Strategy

| Target | When |
| --- | --- |
| `main` | New features, breaking changes, all active development. It releases the v6.x series; every v5.x release is cut from `5.x` |
| `5.x` | Security fixes, backward-compatible bug fixes, and backward-compatible features at the maintainers' discretion for the v5.x series |

A fix is backported only when it stands on the maintenance branch's own code: the port
needs no other change that the branch lacks. When part of a fix depends on a change
that was not backported, backport the part that does not and say in the pull request
what was left out. The fsck fix for SHA-256 object IDs went to `5.x` this way: the
object ID patterns were ported, and reading warnings from stderr was not.

A problem that appears only in a SHA-256 repository is a bug, not a missing feature,
and follows the same rule. A backported fix brings its own SHA-256 specs, but CI on a
maintenance branch does not run the integration specs against SHA-256 repositories;
that run is for `main` only.

A fix that changes the class of a raised exception is a backward-compatible bug fix
only when every `rescue` clause that caught the old class still catches the new one:
the new class subclasses the old, or the old is kept as a catchable alias. Otherwise it
is a behavior change with no deprecation path and ships in the next major with an
`UPGRADING.md` entry. When a maintenance branch documents a contract that the old
behavior breaks, that branch gets a documentation fix instead. The reason is recorded
in [ADR-0008](../docs/adr/0008-errors-from-outside-the-gem-are-converted-at-the-boundary-that-admits-them.md).
