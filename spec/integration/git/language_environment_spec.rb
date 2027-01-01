# frozen_string_literal: true

require 'spec_helper'

# Integration coverage for the `LANGUAGE` entry in `Git::ExecutionContext#env_overrides`.
#
# gettext reads `LANGUAGE` ahead of `LC_ALL`, so on some hosts a caller's `LANGUAGE`
# alone translates git's messages in spite of the `LC_ALL` pin, and the code in lib/
# that matches git's English text stops recognizing them. The gem unsets `LANGUAGE`
# for every git command it runs.
#
# Whether `LANGUAGE` translates git's output depends on the host's libc and on which
# message catalogs are installed, so an example that looked for English text would pass
# on most CI runners with or without the entry. This example checks the mechanism
# instead: a program git starts must not see the caller's `LANGUAGE`. That holds, or
# fails, on every platform.
RSpec.describe 'LANGUAGE in the environment git runs in', :integration do
  include_context 'in an empty repository'

  # The subject is what git inherits from the calling process, so ENV is the only way to
  # give it a caller's LANGUAGE. The value is set for the example and restored
  # afterward, as git_configure_spec.rb does for GIT_CONFIG_GLOBAL.
  around do |example|
    saved = ENV.fetch('LANGUAGE', nil)
    ENV['LANGUAGE'] = 'de'
    example.run
  ensure
    saved.nil? ? ENV.delete('LANGUAGE') : ENV['LANGUAGE'] = saved
  end

  # A pre-commit hook that records the LANGUAGE it was started with, or "unset".
  # core.hooksPath is pinned because a value in the machine's global or system config
  # would otherwise keep git from running the hook.
  before do
    write_file('.git/hooks/pre-commit', %(#!/bin/sh\nprintf '%s' "${LANGUAGE-unset}" > language.txt\n))
    File.chmod(0o755, File.join(repo_dir, '.git/hooks/pre-commit'))
    repo.config_set('core.hooksPath', File.join(repo_dir, '.git/hooks'))
    write_file('README.md', 'content')
    repo.add('README.md')
  end

  it 'is unset for git and the programs git starts' do
    repo.commit('Initial commit')

    expect(File.read(File.join(repo_dir, 'language.txt'))).to eq('unset')
  end
end
