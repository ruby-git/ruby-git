# frozen_string_literal: true

require_relative 'support/external_tool'

# GitHub Actions workflow linting with arbitre, configured in .github/arbitre.yaml.
#
# This task is not part of the default task and bin/setup does not check for its tools,
# so it is an opt-in shortcut for the loop that would otherwise run through CI: the
# Workflow Lint job in .github/workflows/continuous_integration.yml runs the same check
# on every pull request and is the check that counts. CI runs the newest arbitre release
# with the runner's shellcheck, so a local run can pass a workflow that CI rejects, or
# the reverse, when the versions differ.
#
# arbitre uses shellcheck to lint the shell in `run:` steps. Without shellcheck it skips
# that part, prints a note and still exits 0, so the task requires shellcheck too: a run
# that passes has checked what the CI job checks.

namespace :lint do
  desc 'Lint the GitHub Actions workflows with arbitre (requires arbitre and shellcheck on PATH)'
  task :actions do
    workflows = Dir.glob(File.expand_path('../.github/workflows/*.{yml,yaml}', __dir__))
    # Without file arguments arbitre looks for a workflows directory above the
    # current directory, so an empty glob would lint whatever it finds there instead of
    # reporting that nothing matched here.
    abort 'rake lint:actions found no workflow files under .github/workflows' if workflows.empty?

    # Checked first so that a missing shellcheck stops the task before arbitre runs
    # without it. Only the exit status matters, so the version it prints is discarded.
    ExternalTool.run(%w[shellcheck --version], task: 'lint:actions', quiet: true, install_hint: <<~HINT)
      Install with one of:
        macOS    brew install shellcheck
        Debian   apt install shellcheck
        Windows  winget install koalaman.shellcheck
      Others: https://github.com/koalaman/shellcheck#installing
    HINT

    # `--pyflakes ''` disables the pyflakes integration, as the CI job does, so the local
    # run and the job check the same things.
    ExternalTool.run(['arbitre', '--pyflakes', '', *workflows], task: 'lint:actions', install_hint: <<~HINT)
      Install with one of:
        macOS    brew tap jdx/arbitre https://github.com/jdx/arbitre
                 brew install --cask jdx/arbitre/arbitre
        pipx     pipx install arbitre
        uv       uv tool install arbitre
        mise     mise use -g github:jdx/arbitre
      Others: https://arbitre.jdx.dev/install
    HINT
  end
end
