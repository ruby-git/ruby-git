# frozen_string_literal: true

require 'spec_helper'
require 'git/repository'
require 'git/repository/context_helpers'

# Integration tests for Git::Repository::ContextHelpers.
#
# The unit specs cover the path and context handling of every method in the
# module. The one example here needs a real spawn: it shows that a command which
# fails on a missing working directory leaves the caller's environment alone.

RSpec.describe Git::Repository::ContextHelpers, :integration do
  include_context 'in an empty repository'

  let(:described_instance) { Git::Repository.new(execution_context: execution_context) }

  describe '#set_working' do
    # Only Windows MRI can fail this example. Ruby there applies a child's environment
    # in the calling process around the spawn, and Ruby Bug 22540 leaves it applied when
    # the spawn fails on its working directory. process_executer 4.1.2 checks the
    # directory first, so a missing one never reaches the spawn (issue 1961).
    #
    # The error is matched by class alone because its message depends on the engine: MRI
    # fails the spawn, while JRuby and TruffleRuby start a child that exits non-zero.
    it 'leaves the environment unchanged when a command fails on a missing working directory' do
      described_instance.set_working(File.join(repo_dir, 'missing'), must_exist: false)
      environment_before = ENV.to_h
      expect { described_instance.untracked_files }.to raise_error(Git::Error)
      expect(ENV.to_h).to eq(environment_before)
    end
  end
end
