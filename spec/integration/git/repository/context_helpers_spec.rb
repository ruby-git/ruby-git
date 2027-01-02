# frozen_string_literal: true

require 'spec_helper'
require 'git/repository'
require 'git/repository/context_helpers'

# Integration tests for Git::Repository::ContextHelpers.
#
# #with_temp_index and #with_temp_working are exercised end-to-end because the
# facade owns the behavior under test: it builds a second repository bound to a
# temporary index or working tree, yields it, and leaves the receiver bound to
# the original. Only real git can show that the yielded repository reads and
# writes the temporary location while the receiver does not.
#
# The temporary path shape and the removal of the temporary directory need no
# git and are covered by the unit specs. #chdir, #with_index, #with_working,
# #set_index, and #set_working are pure path/context manipulations with no
# git-command delegation of their own; the unit specs cover them, and the temp
# variants above cover the derived repository they share.
#
# #with_working and #with_index are exercised here for one path only: a `..`
# directly after a symlink, which the unit specs stub and only a real symlink
# can confirm. #set_working and #set_index expand their path with the same
# private helper.

RSpec.describe Git::Repository::ContextHelpers, :integration do
  include_context 'in an empty repository'

  let(:described_instance) { Git::Repository.new(execution_context: execution_context) }

  before do
    write_file('tracked.txt', "tracked\n")
    repo.add('tracked.txt')
    repo.commit('Initial commit')
  end

  describe 'repository environment isolation' do
    it 'keeps refs, objects, working files and the index in the explicitly opened repository' do
      Dir.mktmpdir do |other_dir|
        other = init_test_repo(other_dir)
        other.commit('Other', allow_empty: true)
        other_head = other.rev_parse('HEAD')
        write_file('selected', 'local')

        selectors = {
          'GIT_DIR' => other.git_dir,
          'GIT_COMMON_DIR' => other.git_dir,
          'GIT_OBJECT_DIRECTORY' => File.join(other.git_dir, 'objects'),
          'GIT_WORK_TREE' => other_dir,
          'GIT_INDEX_FILE' => File.join(other.git_dir, 'index')
        }
        previous = ENV.to_h
        begin
          ENV.update(selectors)
          scoped = Git.open(repo_dir)
          scoped.add('selected')
          scoped.commit('Selected')
        ensure
          selectors.each_key { |key| ENV[key] = previous[key] }
        end

        expect(repo.ls_tree('HEAD')['blob'].keys).to contain_exactly('tracked.txt', 'selected')
        expect(other.rev_parse('HEAD')).to eq(other_head)
        expect(other.ls_files).to be_empty
      end
    end
  end

  describe '#with_literal_pathspecs' do
    it 'limits staging, reset, commit and tree lookup to the named files' do
      pattern = 'page [ab]'
      sibling = 'page a'
      write_file(pattern, 'literal')
      write_file(sibling, 'sibling')

      described_instance.with_literal_pathspecs do |literal|
        literal.add(pattern)
        expect(literal.ls_files.keys).to contain_exactly('tracked.txt', pattern)
        literal.add(sibling)
        literal.reset('HEAD', pathspec: pattern)
        expect(literal.ls_files.keys).to contain_exactly('tracked.txt', sibling)
        literal.add(pattern)
        literal.commit('Literal', only: true, pathspec: pattern)
        expect(literal.ls_tree('HEAD')['blob'].keys).to contain_exactly('tracked.txt', pattern)
        expect(literal.ls_tree('HEAD', path: pattern)['blob'].keys).to eq([pattern])
      end

      described_instance.reset('HEAD', pathspec: pattern)
      expect(described_instance.ls_files.keys).to contain_exactly('tracked.txt', pattern)
    end

    it 'treats leading colons, stars and dashes as filename characters' do
      skip 'Colon and star filenames are unavailable on Windows' if Gem.win_platform?

      names = [':(glob)*', '-draft*']
      names.each { |name| write_file(name, 'literal') }
      described_instance.with_literal_pathspecs do |literal|
        literal.add(names)
        literal.commit('Special names', only: true, pathspec: names)
        expect(literal.ls_tree('HEAD', path: names)['blob'].keys).to match_array(names)
      end
    end
  end

  describe '#with_temp_index' do
    before { write_file('extra.txt', "extra\n") }

    it 'reads and writes the temporary index through the yielded repository' do
      staged = nil
      described_instance.with_temp_index do |temp_repo|
        temp_repo.read_tree('HEAD')
        temp_repo.add('extra.txt')
        staged = temp_repo.ls_files.keys
      end
      expect(staged).to contain_exactly('tracked.txt', 'extra.txt')
    end

    it 'leaves the receiver index untouched inside and after the block' do
      original_index = described_instance.index
      receiver_index = nil
      receiver_staged = nil
      described_instance.with_temp_index do |temp_repo|
        temp_repo.add('extra.txt')
        receiver_index = described_instance.index
        receiver_staged = described_instance.ls_files.keys
      end
      expect(receiver_index).to eq(original_index)
      expect(receiver_staged).to contain_exactly('tracked.txt')
      expect(described_instance.index).to eq(original_index)
      expect(described_instance.ls_files.keys).to contain_exactly('tracked.txt')
    end

    it 'leaves an escaped repository bound to the removed index' do
      escaped = described_instance.with_temp_index do |temp_repo|
        temp_repo.read_tree('HEAD')
        temp_repo
      end
      expect(escaped.ls_files).to be_empty
      expect { escaped.add('extra.txt') }.to raise_error(Git::Error)
      expect(escaped.object('HEAD:tracked.txt').contents).to eq('tracked')
    end
  end

  describe '#with_temp_working' do
    it 'changes the process directory to the temporary working directory during the block' do
      pwd_in_block = nil
      yielded_dir = nil
      described_instance.with_temp_working do |temp_repo|
        pwd_in_block = File.realpath(Dir.pwd)
        yielded_dir = File.realpath(temp_repo.dir.to_s)
      end
      expect(pwd_in_block).to eq(yielded_dir)
    end

    it 'changes the process directory back after the block returns' do
      original_pwd = File.realpath(Dir.pwd)
      described_instance.with_temp_working { |_repo| nil }
      expect(File.realpath(Dir.pwd)).to eq(original_pwd)
    end

    it 'changes the process directory back even when the block raises' do
      original_pwd = File.realpath(Dir.pwd)
      expect { described_instance.with_temp_working { |_repo| raise 'block error' } }.to raise_error('block error')
      expect(File.realpath(Dir.pwd)).to eq(original_pwd)
    end

    it 'reads and writes the temporary working tree through the yielded repository' do
      checked_out = nil
      untracked = nil
      described_instance.with_temp_working do |temp_repo|
        temp_repo.checkout_index(all: true)
        checked_out = File.read(File.join(temp_repo.dir, 'tracked.txt'))
        File.write('scratch.txt', "scratch\n")
        untracked = temp_repo.untracked_files
      end
      expect(checked_out).to eq("tracked\n")
      expect(untracked).to contain_exactly('scratch.txt')
    end

    it 'keeps files written in the temporary directory out of the receiver working tree' do
      original_dir = described_instance.dir
      receiver_dir = nil
      receiver_untracked = nil
      described_instance.with_temp_working do |_repo|
        File.write('scratch.txt', "scratch\n")
        receiver_dir = described_instance.dir
        receiver_untracked = described_instance.untracked_files
      end
      expect(receiver_dir).to eq(original_dir)
      expect(receiver_untracked).to be_empty
      expect(described_instance.dir).to eq(original_dir)
      expect(file_exist?('scratch.txt')).to be(false)
    end

    it 'shares the receiver index with the yielded repository' do
      described_instance.with_temp_working do |temp_repo|
        File.write('scratch.txt', "scratch\n")
        temp_repo.add('scratch.txt')
      end
      expect(described_instance.ls_files.keys).to contain_exactly('tracked.txt', 'scratch.txt')
    end

    it 'leaves an escaped repository bound to the removed working directory' do
      escaped = described_instance.with_temp_working { |temp_repo| temp_repo }
      expect { escaped.untracked_files }.to raise_error(Git::Error)
      expect(escaped.object('HEAD:tracked.txt').contents).to eq('tracked')
    end

    # Only Windows MRI can fail this example. Ruby there applies a child's environment
    # in the calling process around the spawn, and Ruby Bug 22540 leaves it applied when
    # the spawn fails on its working directory. process_executer 4.1.2 checks the
    # directory first, so a missing one never reaches the spawn (issue 1961).
    #
    # The error is matched by class alone because its message depends on the engine: MRI
    # fails the spawn, while JRuby and TruffleRuby start a child that exits non-zero.
    it 'leaves the environment unchanged when a command fails on the removed working directory' do
      escaped = described_instance.with_temp_working { |temp_repo| temp_repo }
      environment_before = ENV.to_h
      expect { escaped.untracked_files }.to raise_error(Git::Error)
      expect(ENV.to_h).to eq(environment_before)
    end
  end

  describe '#with_working' do
    context 'when a .. in the path comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      before { FileUtils.mkdir_p(File.join(real_parent, 'other')) }

      it 'binds the yielded repository to the directory beside the target of the link' do
        expect { |block| described_instance.with_working(File.join(link, '..', 'other'), &block) }
          .to yield_with_args(have_attributes(dir: Pathname.new(File.join(real_parent, 'other'))))
      end
    end
  end

  describe '#with_index' do
    context 'when a .. in the path comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      it 'binds the yielded repository to the index beside the target of the link' do
        expect { |block| described_instance.with_index(File.join(link, '..', 'index'), &block) }
          .to yield_with_args(have_attributes(index: Pathname.new(File.join(real_parent, 'index'))))
      end
    end
  end
end
