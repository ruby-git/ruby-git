# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Repository-relative remotes', :integration do
  include Git::IntegrationTestHelpers

  let(:workspace) { Dir.mktmpdir }
  let(:worktree) { init_test_repo(File.join(workspace, 'project', 'worktree')) }
  let(:bare_repository) { Git.init(File.join(workspace, 'project', 'bare.git'), bare: true) }
  let(:caller_dir) { File.join(workspace, 'caller', 'current') }
  let(:intended_remote) { File.join(workspace, 'project', 'remote.git') }
  let(:other_remote) { File.join(workspace, 'caller', 'remote.git') }

  before do
    FileUtils.mkdir_p(caller_dir)
    FileUtils.mkdir_p(File.dirname(intended_remote))
    [intended_remote, other_remote].each { |path| Git.init(path, bare: true) }

    File.write(File.join(worktree.execution_context.git_work_dir, 'sample.txt'), "sample\n")
    worktree.add('sample.txt')
    worktree.commit('Initial commit')
    worktree.push(intended_remote, 'HEAD:refs/heads/intended')
    worktree.push(other_remote, 'HEAD:refs/heads/other')
    worktree.remote_add('relative', '../remote.git')
    bare_repository.remote_add('relative', '../remote.git')
  end

  after do
    FileUtils.remove_entry(workspace)
  end

  it 'lists the same refs via the remote name and a relative path outside the working tree' do
    Dir.chdir(caller_dir) do
      expect(worktree.ls_remote('relative').fetch('branches').keys).to eq(['intended'])
      expect(worktree.ls_remote('../remote.git').fetch('branches').keys).to eq(['intended'])
    end
  end

  it 'fetches the intended remote from outside the working tree' do
    Dir.chdir(caller_dir) { worktree.fetch('relative') }

    expect(worktree.branch_list.map(&:refname)).to include('refs/remotes/relative/intended')
  end

  it 'pulls from the intended relative path outside the working tree' do
    Dir.chdir(caller_dir) { worktree.pull('../remote.git', 'intended') }
  end

  it 'fetches from the intended path when adding a remote with fetch enabled' do
    Dir.chdir(caller_dir) { worktree.remote_add('with-fetch', '../remote.git', fetch: true) }

    expect(worktree.branch_list.map(&:refname)).to include('refs/remotes/with-fetch/intended')
  end

  it 'pushes only to the intended remote from outside the working tree' do
    Dir.chdir(caller_dir) { worktree.push('relative', 'HEAD:refs/heads/pushed') }

    expect(Git.ls_remote(intended_remote).fetch('branches').keys).to include('pushed')
    expect(Git.ls_remote(other_remote).fetch('branches').keys).to eq(['other'])
  end

  it 'resolves a relative remote from the root of a bare repository' do
    below_root = File.join(bare_repository.git_dir, 'refs')

    Dir.chdir(below_root) do
      expect(bare_repository.ls_remote('../remote.git').fetch('branches').keys).to eq(['intended'])
    end
    Dir.chdir(caller_dir) { bare_repository.fetch('relative') }
    expect(bare_repository.branch_list.map(&:refname)).to include('refs/remotes/relative/intended')
    Dir.chdir(caller_dir) do
      bare_repository.push('relative', 'refs/remotes/relative/intended:refs/heads/pushed')
    end

    expect(Git.ls_remote(intended_remote).fetch('branches').keys).to include('pushed')
    expect(Git.ls_remote(other_remote).fetch('branches').keys).to eq(['other'])
  end
end
