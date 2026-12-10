#!/usr/bin/env bash
set -euo pipefail

# Run bin/setup once in a checkout, then point a linked worktree at its own hooks.
#
# Usage: run-bin-setup-once.sh [checkout]
#
# With no argument the checkout is the one this script is in. This hook is shared by
# every agent configured for this repo (GitHub Copilot via .github/hooks/, Claude Code
# via .claude/settings.json), so do not assume the caller's working directory.
#
# The hooks run it when a session starts in a checkout. No session starts in a
# worktree created part-way through a session, so .github/copilot-instructions.md
# tells an agent to run it with that worktree as the argument.
command -v git >/dev/null 2>&1 || exit 0
cd "${1:-$(dirname "${BASH_SOURCE[0]}")/../..}" || exit 0

# Skip if this repo does not use bin/setup.
[[ -x "./bin/setup" ]] || exit 0

# Keep setup idempotent per-worktree. The marker is shared across agents so that
# cloning and opening the repo in two different tools does not run setup twice.
marker="$(git rev-parse --git-path agent-bin-setup.done 2>/dev/null)" || exit 0

# Every worktree reads core.hooksPath from the shared config, so they all run one
# checkout's hooks, and what that value is depends on which tool wrote it last: husky
# writes the relative ".husky/_", and Claude Code writes the absolute path of the main
# checkout's ".husky/_" when it creates a worktree. The hooks differ by branch: the
# commit-msg hook on main requires a commitlint plugin that 5.x does not have, so a
# commit in a 5.x worktree fails under main's hook.
#
# A linked worktree therefore gets a value of its own, which wins over the shared one,
# and the shared one is left as it was found. The main checkout needs no value of its
# own: both forms of the shared value name its hooks.
linked_worktree() {
  [[ "$(git rev-parse --git-dir)" != "$(git rev-parse --git-common-dir)" ]]
}

# Put the shared core.hooksPath back to what it was before bin/setup ran: the value it
# had, which may be empty, or no value at all. A failure here must not replace the
# exit status of the script, so it is ignored.
#
# Two setups running at once in two linked worktrees are not kept apart. The second
# can record the value husky wrote for the first and put that back, which leaves the
# shared value as the relative ".husky/_": what every bin/setup left behind before
# this script restored anything. A worktree with a value of its own is not affected.
# A lock would close the gap, but a lock left behind by a killed setup would stop
# every later one.
restore_shared_hooks_path() {
  if [[ "$shared_hooks_path_was_set" == true ]]; then
    git config --local core.hooksPath "$shared_hooks_path" || true
  else
    git config --local --unset-all core.hooksPath || true
  fi
}

if [[ ! -f "$marker" ]]; then
  # bin/setup runs npm install, which has husky write core.hooksPath to the shared
  # config. In a linked worktree, put the old value back when this script exits,
  # whether bin/setup succeeds or fails part-way.
  if linked_worktree; then
    if shared_hooks_path="$(git config --local --get core.hooksPath)"; then
      shared_hooks_path_was_set=true
    else
      shared_hooks_path_was_set=false
    fi
    trap restore_shared_hooks_path EXIT
  fi

  ./bin/setup

  mkdir -p "$(dirname "$marker")"
  touch "$marker"
fi

# This runs whether or not bin/setup ran just now, so a worktree that was set up
# before this script set the value gets it the next time the script runs. Each
# setting is written only when it differs, so a run that changes nothing writes
# nothing.
#
# Once extensions.worktreeConfig is on, git applies a shared core.bare or
# core.worktree to every worktree, where before it applied them to the main one only.
# In a bare clone with linked worktrees that makes every worktree bare, and commits
# in them fail. git-worktree(1) says to move both settings to the main worktree's
# config.worktree first. This script does not move them: it leaves the extension off
# and the worktree without a value of its own, and says so.
if linked_worktree && [[ -d .husky/_ ]]; then
  if [[ "$(git config --get extensions.worktreeConfig || true)" != true ]]; then
    if [[ "$(git config --local --type=bool --get core.bare || true)" == true ]] ||
      git config --local --get core.worktree >/dev/null; then
      echo "run-bin-setup-once.sh: not giving this worktree its own core.hooksPath." >&2
      echo "The shared config sets core.bare or core.worktree. Move it to the main" >&2
      echo "worktree's config.worktree before extensions.worktreeConfig is turned on:" >&2
      echo "see CONFIGURATION FILE in git-worktree(1)." >&2
      exit 0
    fi
    git config extensions.worktreeConfig true
  fi
  if [[ "$(git config --worktree --get core.hooksPath || true)" != .husky/_ ]]; then
    git config --worktree core.hooksPath .husky/_
  fi
fi
