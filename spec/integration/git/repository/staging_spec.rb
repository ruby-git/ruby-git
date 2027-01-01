# frozen_string_literal: true

require 'spec_helper'
require 'git/repository'
require 'git/repository/staging'

# Integration tests for Git::Repository::Staging.
#
# #ignored_files, #apply, #apply_mail, and #read_tree are exercised end-to-end
# because they each perform facade-owned logic beyond simple delegation:
#   - #ignored_files post-processes git output (splitting + path unescaping)
#   - #apply and #apply_mail guard on File.exist? before calling git, and resolve a
#     relative path against the process working directory although git runs in the
#     working tree
#   - #read_tree owns option whitelisting and maps opts={} to command kwargs
#
# Single-command delegators whose only facade behavior is option whitelisting
# (#add, #reset, #rm, #clean) are covered by underlying command integration specs:
#   spec/integration/git/commands/add_spec.rb
#   spec/integration/git/commands/reset_spec.rb
#   spec/integration/git/commands/rm_spec.rb
#   spec/integration/git/commands/clean_spec.rb
#
# #mv is also a single-command delegator and is covered by:
#   spec/integration/git/commands/mv_spec.rb
# Unlike the methods above, #mv adds two input pre-processing behaviors beyond
# option whitelisting: Array source normalization (*Array(source)) and injecting
# verbose: true. These are pure-Ruby transforms with no git involvement; the unit
# specs cover them fully and real git adds no additional signal.

RSpec.describe Git::Repository::Staging, :integration do
  include_context 'in an empty repository'

  let(:described_instance) { Git::Repository.new(execution_context: execution_context) }

  describe '#ignored_files' do
    before do
      write_file('.gitignore', "*.log\n")
      repo.add(all: true)
      repo.commit('Add gitignore')
    end

    context 'when there are no ignored files' do
      it 'returns an empty array' do
        expect(described_instance.ignored_files).to eq([])
      end
    end

    context 'when ignored files exist' do
      before do
        write_file('debug.log', 'log')
        write_file('tmp/trace.log', 'log')
      end

      it 'returns the ignored file paths relative to the repository root' do
        expect(described_instance.ignored_files).to contain_exactly('debug.log', 'tmp/trace.log')
      end

      it 'does not include tracked or untracked non-ignored files' do
        write_file('keep.txt', 'content')
        expect(described_instance.ignored_files).not_to include('keep.txt', '.gitignore')
      end
    end
  end

  describe '#apply' do
    let(:patch_file) { File.join(repo_dir, 'changes.patch') }

    before do
      write_file('hello.txt', "hello\n")
      repo.add(all: true)
      repo.commit('Initial commit')
      write_file('hello.txt', "hello world\n")
      patch_content = execution_context.command_capturing('diff', 'HEAD', chomp: false, chdir: repo_dir).stdout
      File.write(patch_file, patch_content, mode: 'wb')
      write_file('hello.txt', "hello\n") # restore original content
    end

    context 'when the patch file exists' do
      it 'applies the patch to the working tree' do
        described_instance.apply(patch_file)
        expect(read_file('hello.txt')).to eq("hello world\n")
      end
    end

    context 'with a relative path and a process working directory outside the working tree' do
      let(:process_dir) { File.realpath(Dir.mktmpdir('process_dir')) }

      # The subject resolves a relative path against the process working directory,
      # which has no seam, so the example has to change it
      around do |example|
        Dir.chdir(process_dir) { example.run }
        FileUtils.rm_rf(process_dir)
      end

      before do
        FileUtils.mv(patch_file, File.join(process_dir, 'changes.patch'))
        write_file('changes.patch', 'not a patch')
      end

      it 'applies the patch in the process working directory, not the one in the working tree' do
        described_instance.apply('changes.patch')
        expect(read_file('hello.txt')).to eq("hello world\n")
      end

      it 'applies a patch whose path has backslashes', if: Gem.win_platform? do
        FileUtils.mkdir(File.join(process_dir, 'patches'))
        FileUtils.mv(File.join(process_dir, 'changes.patch'), File.join(process_dir, 'patches', 'fix.patch'))
        described_instance.apply('patches\\fix.patch')
        expect(read_file('hello.txt')).to eq("hello world\n")
      end
    end

    context 'with a filename and a process working directory that are not ASCII' do
      let(:parent_dir) { File.realpath(Dir.mktmpdir('process_dir')) }
      let(:process_dir) { File.join(parent_dir, "caf\u00e9").tap { |dir| Dir.mkdir(dir) } }

      # The subject resolves a relative path against the process working directory,
      # which has no seam, so the example has to change it
      around do |example|
        Dir.chdir(process_dir) { example.run }
        FileUtils.rm_rf(parent_dir)
      end

      before { FileUtils.mv(patch_file, File.join(process_dir, "\u8868.patch")) }

      it 'applies the patch' do
        described_instance.apply("\u8868.patch")
        expect(read_file('hello.txt')).to eq("hello world\n")
      end

      it 'applies the patch when the encoding of the filename cannot represent the directory',
         if: Gem.win_platform? do
        described_instance.apply("\u8868.patch".encode(Encoding::Windows_31J))
        expect(read_file('hello.txt')).to eq("hello world\n")
      end
    end

    context 'when the patch file does not exist' do
      it 'returns nil without raising' do
        expect(described_instance.apply('/nonexistent/fix.patch')).to be_nil
      end

      it 'leaves the working tree unchanged' do
        described_instance.apply('/nonexistent/fix.patch')
        expect(read_file('hello.txt')).to eq("hello\n")
      end
    end
  end

  describe '#apply_mail' do
    let(:mbox_file) { File.join(repo_dir, 'patch.mbox') }

    before do
      write_file('hello.txt', "hello\n")
      repo.add(all: true)
      repo.commit('Initial commit')
      write_file('hello.txt', "hello world\n")
      repo.add(all: true)
      repo.commit('add world')
      mbox_content = execution_context.command_capturing(
        'format-patch', '-1', 'HEAD', '--stdout', chomp: false, chdir: repo_dir
      ).stdout
      File.write(mbox_file, mbox_content, mode: 'wb')
      repo.reset('HEAD~1', hard: true)
    end

    context 'when the mbox file exists' do
      it 'applies the patch to the current branch' do
        described_instance.apply_mail(mbox_file)
        expect(read_file('hello.txt')).to eq("hello world\n")
      end
    end

    context 'with a relative path and a process working directory outside the working tree' do
      let(:process_dir) { File.realpath(Dir.mktmpdir('process_dir')) }

      # The subject resolves a relative path against the process working directory,
      # which has no seam, so the example has to change it
      around do |example|
        Dir.chdir(process_dir) { example.run }
        FileUtils.rm_rf(process_dir)
      end

      before do
        FileUtils.mv(mbox_file, File.join(process_dir, 'patch.mbox'))
        write_file('patch.mbox', 'not a patch')
      end

      it 'applies the patch in the process working directory, not the one in the working tree' do
        described_instance.apply_mail('patch.mbox')
        expect(read_file('hello.txt')).to eq("hello world\n")
      end

      it 'applies the patches in a Maildir' do
        %w[cur new tmp].each { |name| FileUtils.mkdir_p(File.join(process_dir, 'maildir', name)) }
        FileUtils.mv(File.join(process_dir, 'patch.mbox'), File.join(process_dir, 'maildir', 'new', '1'))
        described_instance.apply_mail('maildir')
        expect(read_file('hello.txt')).to eq("hello world\n")
      end
    end

    context 'when the mbox file does not exist' do
      it 'returns nil without raising' do
        expect(described_instance.apply_mail('/nonexistent/patch.mbox')).to be_nil
      end

      it 'leaves the working tree unchanged' do
        described_instance.apply_mail('/nonexistent/patch.mbox')
        expect(read_file('hello.txt')).to eq("hello\n")
      end
    end
  end
end
