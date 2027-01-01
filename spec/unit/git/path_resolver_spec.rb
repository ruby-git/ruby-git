# frozen_string_literal: true

require 'spec_helper'
require 'git/path_resolver'

RSpec.describe Git::PathResolver do
  describe '.resolve_paths' do
    subject(:paths) { described_class.resolve_paths(**args) }

    context 'with a working directory for a non-bare repository' do
      let(:args) { { working_directory: '/repo' } }

      it 'resolves the working directory to an absolute path' do
        expect(paths[:working_directory]).to eq(File.expand_path('/repo'))
      end

      it 'defaults the repository to <working_directory>/.git' do
        expect(paths[:repository]).to eq(File.expand_path('/repo/.git'))
      end

      it 'defaults the index to <repository>/index' do
        expect(paths[:index]).to eq(File.expand_path('/repo/.git/index'))
      end
    end

    context 'when no working directory is given for a non-bare repository' do
      let(:args) { {} }

      it 'defaults the working directory to the current directory' do
        expect(paths[:working_directory]).to eq(File.expand_path(Dir.pwd))
      end
    end

    context 'with an explicit repository path' do
      let(:args) { { working_directory: '/repo', repository: '/custom/git' } }

      it 'uses the given repository path' do
        expect(paths[:repository]).to eq(File.expand_path('/custom/git'))
      end

      it 'derives the index from the explicit repository path when no index is given' do
        expect(paths[:index]).to eq(File.expand_path('/custom/git/index'))
      end
    end

    context 'with an explicit index path' do
      let(:args) { { working_directory: '/repo', index: '/custom/index' } }

      it 'uses the given index path' do
        expect(paths[:index]).to eq(File.expand_path('/custom/index'))
      end
    end

    context 'with a relative path' do
      # Relative paths expand against the process cwd with no seam, so pin it
      around { |example| Dir.chdir(Dir.tmpdir) { example.run } }

      context 'for the index' do
        let(:args) { { working_directory: '/repo', index: 'scratch.index' } }

        it 'expands the index against the process working directory' do
          expect(paths[:index]).to eq(File.join(Dir.pwd, 'scratch.index'))
        end
      end

      context 'for the repository' do
        let(:args) { { working_directory: '/repo', repository: 'sep.git' } }

        it 'expands the repository against the process working directory' do
          expect(paths[:repository]).to eq(File.join(Dir.pwd, 'sep.git'))
        end
      end
    end

    shared_examples 'a relative path that cannot be expanded' do |option, path, message|
      let(:args) { { working_directory: '/repo', option => path } }

      before do
        allow(File).to receive(:expand_path).and_call_original
        allow(File).to receive(:expand_path).with(path, nil).and_raise(Errno::ENOENT, 'getcwd')
      end

      it 'raises Git::Error with the system error as cause' do
        expect { paths }.to raise_error(Git::Error, /#{message}/) do |error|
          expect(error.cause).to be_a(Errno::ENOENT)
        end
      end
    end

    context 'when the working directory has been removed and the index path is relative' do
      it_behaves_like 'a relative path that cannot be expanded',
                      :index, 'scratch.index', 'Failed to resolve the index file'
    end

    context 'when the working directory has been removed and the repository path is relative' do
      it_behaves_like 'a relative path that cannot be expanded',
                      :repository, 'sep.git', 'Failed to resolve the repository directory'
    end

    context 'when the repository is bare' do
      let(:args) { { repository: '/repo.git', bare: true } }

      it 'resolves the working directory to nil' do
        expect(paths[:working_directory]).to be_nil
      end

      it 'uses the given repository path' do
        expect(paths[:repository]).to eq(File.expand_path('/repo.git'))
      end

      it 'places the index inside the repository' do
        expect(paths[:index]).to eq(File.expand_path('/repo.git/index'))
      end
    end

    context 'when the repository is bare and no repository path is given' do
      # Relative paths expand against the process cwd with no seam, so pin it
      around { |example| Dir.chdir(Dir.tmpdir) { example.run } }

      let(:args) { { bare: true } }

      it 'defaults the repository to the current directory' do
        expect(paths[:repository]).to eq(File.expand_path(Dir.pwd))
      end
    end

    context 'when the repository path is a gitdir pointer file' do
      let(:tmp_dir) { Dir.mktmpdir }
      let(:pointer_file) { File.join(tmp_dir, '.git') }
      let(:target_dir) { File.join(tmp_dir, 'actual-git-dir') }
      let(:args) { { working_directory: tmp_dir, repository: pointer_file } }

      before do
        FileUtils.mkdir_p(target_dir)
        File.write(pointer_file, "gitdir: #{target_dir}\n")
      end

      after { FileUtils.rm_rf(tmp_dir) }

      it 'follows the pointer to the target repository directory' do
        expect(paths[:repository]).to eq(File.expand_path(target_dir))
      end
    end

    context 'when the repository path is a gitdir pointer with a relative target' do
      let(:tmp_dir) { Dir.mktmpdir }
      let(:pointer_base) { File.join(tmp_dir, 'pointer-base') }
      let(:other_working_dir) { File.join(tmp_dir, 'other-working-dir') }
      let(:pointer_file) { File.join(pointer_base, '.git') }
      let(:args) { { working_directory: other_working_dir, repository: pointer_file } }

      before do
        FileUtils.mkdir_p(pointer_base)
        FileUtils.mkdir_p(other_working_dir)
        File.write(pointer_file, "gitdir: actual-git-dir\n")
      end

      after { FileUtils.rm_rf(tmp_dir) }

      it 'resolves the relative target against the pointer file directory' do
        expect(paths[:repository]).to eq(File.expand_path('actual-git-dir', pointer_base))
      end

      it 'does not resolve the relative target against working_directory' do
        expect(paths[:repository]).not_to eq(File.expand_path('actual-git-dir', other_working_dir))
      end
    end

    context 'when a relative gitdir pointer target has a .. directly after a symlink' do
      let(:pointer_base) { File.expand_path('/work/linksub') }
      let(:real_base) { File.expand_path('/work/super/sub') }
      let(:pointer_file) { File.join(pointer_base, '.git') }
      let(:args) { { working_directory: pointer_base, repository: pointer_file } }

      before do
        allow(File).to receive(:file?).with(pointer_file).and_return(true)
        allow(File).to receive(:read).with(pointer_file).and_return("gitdir: ../.git/modules/sub\n")
        allow(Gem).to receive(:win_platform?).and_return(false)
        allow(File).to receive(:symlink?).with(pointer_base).and_return(true)
        allow(File).to receive(:directory?).with(real_base).and_return(true)
        allow(File).to receive(:stat).with(File.join(real_base, '.')).and_return(instance_double(File::Stat))
      end

      context 'when the symlink points at a directory' do
        before { allow(File).to receive(:realpath).with(pointer_base).and_return(real_base) }

        it 'resolves the target from the real directory of the pointer file' do
          expect(paths[:repository]).to eq(File.expand_path('/work/super/.git/modules/sub'))
        end
      end

      context 'when the symlink cannot be followed' do
        before { allow(File).to receive(:realpath).with(pointer_base).and_raise(Errno::ENOENT, pointer_base) }

        it 'raises Git::Error with the system error as cause' do
          expect { paths }.to raise_error(Git::Error, /Failed to resolve the gitdir pointer target/) do |error|
            expect(error.cause).to be_a(Errno::ENOENT)
          end
        end
      end
    end

    context 'when the gitdir pointer file cannot be read' do
      let(:pointer_file) { File.expand_path('/repo/.git') }
      let(:args) { { working_directory: '/repo', repository: pointer_file } }

      before do
        allow(File).to receive(:file?).with(pointer_file).and_return(true)
        allow(File).to receive(:read).with(pointer_file).and_raise(Errno::EACCES, pointer_file)
      end

      it 'raises Git::Error with the system error as cause' do
        expect { paths }.to raise_error(Git::Error, /gitdir pointer file.*Permission denied/) do |error|
          expect(error.cause).to be_a(Errno::EACCES)
        end
      end
    end

    context 'when the working directory has been removed' do
      let(:args) { {} }

      before do
        allow(File).to receive(:expand_path).and_call_original
        allow(File).to receive(:expand_path).with('.', nil).and_raise(Errno::ENOENT, 'getcwd')
      end

      it 'raises Git::Error with the system error as cause' do
        expect { paths }.to raise_error(Git::Error, /Failed to resolve the working directory/) do |error|
          expect(error.cause).to be_a(Errno::ENOENT)
        end
      end
    end

    context 'when the bare repository path cannot be expanded' do
      let(:args) { { bare: true } }

      before do
        allow(File).to receive(:expand_path).and_call_original
        allow(File).to receive(:expand_path).with('.', nil).and_raise(Errno::ENOENT, 'getcwd')
      end

      it 'raises Git::Error with the system error as cause' do
        expect { paths }.to raise_error(Git::Error, /Failed to resolve the repository directory/) do |error|
          expect(error.cause).to be_a(Errno::ENOENT)
        end
      end
    end

    context 'when the repository path is a file without a gitdir pointer' do
      let(:tmp_dir) { Dir.mktmpdir }
      let(:plain_file) { File.join(tmp_dir, '.git') }
      let(:args) { { working_directory: tmp_dir, repository: plain_file } }

      before { File.write(plain_file, "not a pointer\n") }

      after { FileUtils.rm_rf(tmp_dir) }

      it 'returns the file path unchanged' do
        expect(paths[:repository]).to eq(File.expand_path(plain_file))
      end
    end
  end

  describe '.root_of_worktree' do
    subject(:root) { described_class.root_of_worktree(working_dir, **call_options) }

    let(:working_dir) { Dir.mktmpdir }
    let(:call_options) { {} }
    let(:execution_context) { instance_double(Git::ExecutionContext::Global) }
    let(:rev_parse_command) { instance_double(Git::Commands::RevParse) }

    before do
      allow(Git::ExecutionContext::Global).to receive(:new).and_return(execution_context)
      allow(Git::Commands::RevParse).to receive(:new).with(execution_context).and_return(rev_parse_command)
    end

    after { FileUtils.rm_rf(working_dir) }

    context 'when the directory is inside a working tree' do
      before do
        allow(rev_parse_command).to(
          receive(:call)
            .with(show_toplevel: true, chdir: File.expand_path(working_dir))
            .and_return(command_result('/toplevel'))
        )
      end

      it 'returns the toplevel reported by git rev-parse' do
        expect(root).to eq('/toplevel')
      end

      it 'constructs an execution context with default binary_path and git_ssh' do
        expect(Git::ExecutionContext::Global).to(
          receive(:new).with(binary_path: :use_global_config, git_ssh: :use_global_config)
        )
        root
      end
    end

    context 'when binary_path is given' do
      let(:call_options) { { binary_path: '/custom/git' } }

      before do
        allow(rev_parse_command).to receive(:call).and_return(command_result('/toplevel'))
      end

      it 'passes the binary_path to the execution context' do
        expect(Git::ExecutionContext::Global).to(
          receive(:new).with(binary_path: '/custom/git', git_ssh: :use_global_config)
        )
        root
      end
    end

    context 'when git_ssh is given' do
      let(:call_options) { { git_ssh: '/custom/ssh' } }

      before do
        allow(rev_parse_command).to receive(:call).and_return(command_result('/toplevel'))
      end

      it 'passes the git_ssh to the execution context' do
        expect(Git::ExecutionContext::Global).to(
          receive(:new).with(binary_path: :use_global_config, git_ssh: '/custom/ssh')
        )
        root
      end
    end

    context 'when git_ssh is nil (explicitly unset)' do
      let(:call_options) { { git_ssh: nil } }

      before do
        allow(rev_parse_command).to receive(:call).and_return(command_result('/toplevel'))
      end

      it 'passes nil git_ssh to the execution context' do
        expect(Git::ExecutionContext::Global).to(
          receive(:new).with(binary_path: :use_global_config, git_ssh: nil)
        )
        root
      end
    end

    context 'when the directory does not exist' do
      let(:working_dir) do
        # Generate a path that is guaranteed not to exist by creating and
        # immediately deleting a temp directory.
        path = Dir.mktmpdir
        FileUtils.rm_rf(path)
        path
      end

      it 'raises ArgumentError indicating the directory does not exist' do
        expect { root }.to raise_error(ArgumentError, /does not exist/)
      end
    end

    context 'when the path is a file rather than a directory' do
      let(:parent_dir) { Dir.mktmpdir }
      let(:working_dir) do
        path = File.join(parent_dir, 'not-a-dir')
        File.write(path, '')
        path
      end

      after { FileUtils.rm_rf(parent_dir) }

      it 'raises ArgumentError indicating the path is not a directory' do
        expect { root }.to raise_error(ArgumentError, /is not a directory/)
      end
    end

    context 'when the working directory path cannot be expanded' do
      before do
        # A relative path is expanded against Dir.pwd, which fails when the
        # process working directory has been removed.
        allow(File).to receive(:expand_path).with(working_dir, nil).and_raise(Errno::ENOENT, 'getcwd')
      end

      it 'raises Git::Error with the system error as cause' do
        expect { root }.to raise_error(Git::Error, /Failed to expand the working directory path/) do |error|
          expect(error.cause).to be_a(Errno::ENOENT)
        end
      end
    end

    context 'when the directory is not in a git working tree' do
      before do
        failure = Git::FailedError.new(command_result('', stderr: 'fatal', exitstatus: 128))
        allow(rev_parse_command).to receive(:call).and_raise(failure)
      end

      it 'raises ArgumentError indicating the directory is not in a working tree' do
        expect { root }.to raise_error(ArgumentError, /is not in a git working tree/)
      end
    end
  end

  describe '.expand_path' do
    subject(:expanded) { described_class.expand_path(path, 'Failed to resolve the directory', base: base) }

    let(:base) { nil }

    context 'with a relative path and no base' do
      let(:path) { 'scratch' }

      it 'expands the path against the process working directory' do
        expect(expanded).to eq(File.join(Dir.pwd, 'scratch'))
      end
    end

    context 'with a relative path and a base' do
      let(:path) { 'scratch' }
      let(:base) { '/output' }

      it 'expands the path against the base' do
        expect(expanded).to eq(File.expand_path('/output/scratch'))
      end
    end

    context 'with an absolute path and a base' do
      let(:path) { '/abs/scratch' }
      let(:base) { '/output' }

      it 'ignores the base' do
        expect(expanded).to eq(File.expand_path('/abs/scratch'))
      end
    end

    context 'with a nil path and a base' do
      let(:path) { nil }
      let(:base) { '/output' }

      it 'returns the base' do
        expect(expanded).to eq(File.expand_path('/output'))
      end
    end

    context 'with a ~user path for a user that does not exist' do
      let(:path) { '~no-such-user-for-ruby-git/scratch' }

      it 'raises ArgumentError' do
        expect { expanded }.to raise_error(ArgumentError, /user no-such-user-for-ruby-git/)
      end
    end

    context 'with a ~-prefixed path and a base' do
      include_context 'with a temporary home directory'

      let(:path) { '~/scratch' }
      let(:base) { '/output' }

      it 'expands ~ to the home directory instead of joining it onto the base' do
        expect(expanded).to eq(File.join(home_dir, 'scratch'))
      end
    end

    context 'when the path cannot be expanded' do
      let(:path) { 'scratch' }
      let(:base) { 'output' }

      before do
        allow(File).to receive(:expand_path).and_call_original
        allow(File).to receive(:expand_path).with('scratch', 'output').and_raise(Errno::ENOENT, 'getcwd')
      end

      it 'raises Git::Error with the given message and the system error as cause' do
        expect { expanded }.to raise_error(Git::Error, /Failed to resolve the directory/) do |error|
          expect(error.cause).to be_a(Errno::ENOENT)
        end
      end
    end

    context 'with a .. in the path, where the operating system follows a symlink before a ..' do
      let(:link) { File.expand_path('/a/link') }
      let(:link_target) { File.expand_path('/a/real/nested') }

      before do
        allow(Gem).to receive(:win_platform?).and_return(false)
        allow(File).to receive(:symlink?).and_return(false)
        allow(File).to receive(:symlink?).with(link).and_return(true)
        allow(File).to receive(:realpath).with(link).and_return(link_target)
        allow(File).to receive(:directory?).and_call_original
        allow(File).to receive(:directory?).with(link_target).and_return(true)
        allow(File).to receive(:stat).with(File.join(link_target, '.')).and_return(instance_double(File::Stat))
      end

      context 'when the .. comes after a name that is not a symlink' do
        let(:path) { '/a/plain/sub/../../repo' }

        it 'removes the name as text' do
          expect(expanded).to eq(File.expand_path('/a/repo'))
        end
      end

      context 'when the .. comes directly after a symlink to a directory' do
        let(:path) { '/a/link/../repo' }

        it 'steps out of the real target of the link' do
          expect(expanded).to eq(File.expand_path('/a/real/repo'))
        end
      end

      context 'when only a . and a doubled separator come between the symlink and the ..' do
        let(:path) { '/a/link/.//../repo/' }

        it 'steps out of the real target of the link' do
          expect(expanded).to eq(File.expand_path('/a/real/repo'))
        end
      end

      context 'when another name comes between the symlink and the ..' do
        let(:path) { '/a/link/sub/..' }

        it 'leaves the symlink in the result' do
          expect(expanded).to eq(link)
        end
      end

      context 'when the path is a Pathname' do
        let(:path) { Pathname.new('/a/link/../repo') }

        it 'steps out of the real target of the link' do
          expect(expanded).to eq(File.expand_path('/a/real/repo'))
        end
      end

      context 'when the path starts with .. and the base is a symlink' do
        let(:path) { '../repo' }
        let(:base) { link }

        it 'steps out of the real target of the base' do
          expect(expanded).to eq(File.expand_path('/a/real/repo'))
        end
      end

      context 'when the base has a .. directly after a symlink' do
        let(:path) { 'repo' }
        let(:base) { '/a/link/..' }

        it 'removes the .. in the base as text, because the base must already be resolved' do
          expect(expanded).to eq(File.expand_path('/a/repo'))
        end
      end

      context 'when the path is .. and there is no base' do
        let(:path) { '..' }

        it 'returns the parent of the process working directory' do
          expect(expanded).to eq(File.dirname(Dir.pwd))
        end
      end

      context 'when the path is the .. of the root directory' do
        let(:path) { '/..' }

        it 'returns the root directory' do
          expect(expanded).to eq(File.expand_path('/'))
        end
      end

      context 'when the path is ~-prefixed' do
        include_context 'with a temporary home directory'

        let(:path) { '~/x/../y' }

        it 'expands ~ to the home directory and removes the name as text' do
          expect(expanded).to eq(File.join(home_dir, 'y'))
        end
      end

      context 'when a name before the .. is not valid UTF-8' do
        let(:path) { "/a/caf\xE9/../repo" }

        it 'removes the name as text' do
          expect(expanded).to eq(File.expand_path('/a/repo'))
        end
      end

      context 'when the symlink before the .. is dangling' do
        let(:path) { '/a/link/../repo' }
        let(:error_pattern) { %r{\AFailed to resolve the directory \("/a/link/\.\./repo"\): .*link} }

        before { allow(File).to receive(:realpath).with(link).and_raise(Errno::ENOENT, link) }

        it 'raises ArgumentError with the given message, the path, and the system error as cause' do
          expect { expanded }.to raise_error(ArgumentError, error_pattern) do |error|
            expect(error.cause).to be_a(Errno::ENOENT)
          end
        end
      end

      context 'when the target of the symlink before the .. cannot be reached' do
        let(:path) { '/a/link/../repo' }

        before { allow(File).to receive(:realpath).with(link).and_raise(Errno::EACCES, link) }

        it 'raises ArgumentError with the system error as cause' do
          expect { expanded }.to raise_error(ArgumentError, /Failed to resolve the directory/) do |error|
            expect(error.cause).to be_a(Errno::EACCES)
          end
        end
      end

      context 'when the target of the symlink before the .. cannot be searched' do
        let(:path) { '/a/link/../repo' }

        before do
          allow(File).to receive(:stat).with(File.join(link_target, '.')).and_raise(Errno::EACCES, link_target)
        end

        it 'raises ArgumentError with the system error as cause' do
          expect { expanded }.to raise_error(ArgumentError, /Failed to resolve the directory/) do |error|
            expect(error.cause).to be_a(Errno::EACCES)
          end
        end
      end

      context 'when the symlink before the .. points at a file' do
        let(:path) { '/a/link/../repo' }

        before { allow(File).to receive(:directory?).with(link_target).and_return(false) }

        it 'raises ArgumentError with the system error as cause' do
          expect { expanded }.to raise_error(ArgumentError, /Failed to resolve the directory/) do |error|
            expect(error.cause).to be_a(Errno::ENOTDIR)
          end
        end
      end

      context 'when the process working directory has been removed' do
        let(:path) { '../repo' }

        before do
          allow(File).to receive(:expand_path).and_call_original
          allow(File).to receive(:expand_path).with('', nil).and_raise(Errno::ENOENT, 'getcwd')
        end

        it 'raises Git::Error with the given message and the system error as cause' do
          expect { expanded }.to raise_error(Git::Error, /Failed to resolve the directory/) do |error|
            expect(error.cause).to be_a(Errno::ENOENT)
          end
        end
      end
    end

    context 'with a .. directly after a symlink on Windows, where the operating system applies .. as text' do
      let(:path) { '/a/link/../repo' }

      before do
        allow(Gem).to receive(:win_platform?).and_return(true)
        allow(File).to receive(:symlink?).and_return(true)
      end

      it 'removes the name of the symlink as text' do
        expect(expanded).to eq(File.expand_path('/a/repo'))
      end
    end
  end

  describe '.absolute_path' do
    subject(:absolute) { described_class.absolute_path(path, 'Failed to resolve the patch file') }

    let(:path) { 'fix.patch' }

    context 'when the platform is not Windows' do
      before do
        allow(Gem).to receive(:win_platform?).and_return(false)
        allow(Dir).to receive(:pwd).and_return('/work')
      end

      context 'with a relative path' do
        it 'joins the path to the process working directory' do
          expect(absolute).to eq('/work/fix.patch')
        end
      end

      context 'with an absolute path' do
        let(:path) { '/a/link/../fix.patch/' }

        it 'returns the path as given' do
          expect(absolute).to eq('/a/link/../fix.patch/')
        end
      end

      context 'with a ~-prefixed path' do
        let(:path) { '~/fix.patch' }

        it 'does not expand ~' do
          expect(absolute).to eq('/work/~/fix.patch')
        end
      end

      context 'with a .. in the path' do
        let(:path) { 'link/../fix.patch' }

        it 'leaves the .. for the operating system to apply' do
          expect(absolute).to eq('/work/link/../fix.patch')
        end
      end

      context 'with a backslash in the path' do
        let(:path) { 'patches\\fix.patch' }

        it 'keeps the backslash, which is an ordinary character in a filename' do
          expect(absolute).to eq('/work/patches\\fix.patch')
        end
      end

      context 'with a trailing separator' do
        let(:path) { 'patches/' }

        it 'keeps the separator' do
          expect(absolute).to eq('/work/patches/')
        end
      end

      context 'with a Pathname' do
        let(:path) { Pathname.new('fix.patch') }

        it 'joins the path to the process working directory' do
          expect(absolute).to eq('/work/fix.patch')
        end
      end

      context 'when the path and the process working directory are not ASCII' do
        let(:path) { "\u00e9.patch" }

        before { allow(Dir).to receive(:pwd).and_return("/caf\u00e9") }

        it 'joins the path to the process working directory' do
          expect(absolute).to eq("/caf\u00e9/\u00e9.patch")
        end
      end

      context 'when the process working directory is the root directory' do
        let(:path) { 'fix.patch' }

        before { allow(Dir).to receive(:pwd).and_return('/') }

        it 'adds one separator' do
          expect(absolute).to eq('/fix.patch')
        end
      end

      context 'with a path whose encoding is incompatible with that of the working directory' do
        let(:path) { "\u8868.patch".encode(Encoding::Windows_31J) }

        before { allow(Dir).to receive(:pwd).and_return("/caf\u00e9") }

        it 'joins the bytes of both and keeps the encoding of the path' do
          expect(absolute).to have_attributes(
            b: "/caf\u00e9/".b + path.b, encoding: Encoding::Windows_31J
          )
        end
      end

      context 'when the process working directory has been removed' do
        before { allow(Dir).to receive(:pwd).and_raise(Errno::ENOENT, 'getcwd') }

        it 'raises Git::Error with the given message and the system error as cause' do
          expect { absolute }.to raise_error(Git::Error, /Failed to resolve the patch file/) do |error|
            expect(error.cause).to be_a(Errno::ENOENT)
          end
        end
      end
    end

    context 'when the platform is Windows' do
      before do
        allow(Gem).to receive(:win_platform?).and_return(true)
        allow(File).to receive(:absolute_path).with("\u8868.patch").and_return("C:/work/\u8868.patch")
      end

      context 'with a UTF-8 path' do
        let(:path) { "\u8868.patch" }

        it 'returns the absolute path' do
          expect(absolute).to eq("C:/work/\u8868.patch")
        end
      end

      context 'with a path in another encoding' do
        let(:path) { "\u8868.patch".encode(Encoding::Windows_31J) }

        it 'converts the path to UTF-8 before making it absolute' do
          expect(absolute).to eq("C:/work/\u8868.patch")
        end
      end

      context 'with a binary path' do
        let(:path) { "\u8868.patch".b.freeze }

        it 'reads the bytes as UTF-8 before making the path absolute' do
          expect(absolute).to eq("C:/work/\u8868.patch")
        end
      end

      context 'with a path that cannot be converted to UTF-8' do
        let(:path) { "\x81.patch".dup.force_encoding(Encoding::Windows_31J) }

        let(:error_pattern) { /\AFailed to resolve the patch file \(.*\.patch"\): / }

        it 'raises ArgumentError with the given message and the encoding error as cause' do
          expect { absolute }.to raise_error(ArgumentError, error_pattern) do |error|
            expect(error.cause).to be_a(EncodingError)
          end
        end
      end
    end
  end

  describe '.resolve_path' do
    subject(:resolved) { described_class.resolve_path(path, base) }

    let(:base) { nil }
    let(:link) { File.expand_path('/a/link') }
    let(:link_target) { File.expand_path('/a/real/nested') }

    before do
      allow(Gem).to receive(:win_platform?).and_return(false)
      allow(File).to receive(:symlink?).and_return(false)
      allow(File).to receive(:symlink?).with(link).and_return(true)
      allow(File).to receive(:directory?).and_call_original
      allow(File).to receive(:directory?).with(link_target).and_return(true)
      allow(File).to receive(:stat).with(File.join(link_target, '.')).and_return(instance_double(File::Stat))
    end

    context 'with a .. directly after a symlink to a directory' do
      let(:path) { '/a/link/../out.zip' }

      before { allow(File).to receive(:realpath).with(link).and_return(link_target) }

      it 'steps out of the real target of the link' do
        expect(resolved).to eq(File.expand_path('/a/real/out.zip'))
      end
    end

    context 'with a relative path and a base' do
      let(:path) { 'sub/../out.zip' }
      let(:base) { '/output' }

      it 'expands the path against the base' do
        expect(resolved).to eq(File.expand_path('/output/out.zip'))
      end
    end

    context 'with a .. directly after a symlink that cannot be followed' do
      let(:path) { '/a/link/../out.zip' }

      before { allow(File).to receive(:realpath).with(link).and_raise(Errno::ELOOP, link) }

      it 'raises the system error unchanged' do
        expect { resolved }.to raise_error(Errno::ELOOP, /link/)
      end
    end
  end
end
