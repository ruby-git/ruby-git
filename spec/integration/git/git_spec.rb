# frozen_string_literal: true

require 'spec_helper'

# Integration tests for the Git module entry points: Git.open, Git.bare, Git.init,
# Git.clone, and Git.export.
#
# These exercise real path resolution against real repositories on disk and verify
# that each factory entry point returns a properly configured Git::Repository, and
# that Git.export writes the requested tree with no git metadata left behind.

RSpec.describe Git, :integration do
  include Git::IntegrationTestHelpers

  describe '.open' do
    include_context 'in an empty repository'

    subject(:repository) { Git.open(repo_dir, options) }

    let(:options) { {} }

    it 'exposes the working directory through #dir' do
      expect(repository.dir).to eq(Pathname.new(repo_dir).realpath)
    end

    it 'exposes the repository directory through #repo' do
      expect(repository.repo).to eq(Pathname.new(File.join(repo_dir, '.git')).realpath)
    end

    it 'exposes the index file through #index' do
      expect(repository.index).to eq(repository.repo.join('index'))
    end

    it 'reports a positive repository size through #repo_size' do
      expect(repository.repo_size).to be > 0
    end

    context 'when a repository subdirectory is readable but not searchable' do
      let(:unsearchable_dir) { File.join(repo_dir, '.git', 'objects') }

      before do
        skip 'POSIX file modes are not supported on Windows' if Gem.win_platform?
        skip 'root bypasses POSIX file modes' if Process.euid.zero?

        # Mode 0444 lets Find.find list the directory but makes File.lstat fail
        # on each entry inside it. Mode 0 would instead fail the listing itself,
        # which Find.find swallows under its default ignore_error: true.
        # Open the repository before restricting the mode: Git.open shells out
        # to git, which needs to read the object store.
        repository

        File.write(File.join(unsearchable_dir, 'probe.txt'), 'x' * 10)
        File.chmod(0o444, unsearchable_dir)
      end

      after { File.chmod(0o755, unsearchable_dir) if File.exist?(unsearchable_dir) }

      it 'raises Git::Error with the system error as cause' do
        expect { repository.repo_size }
          .to raise_error(Git::Error, /Failed to compute the repository size/) do |error|
            expect(error.cause).to be_a(Errno::EACCES)
          end
      end
    end

    context 'when a repository subdirectory cannot be listed at all' do
      let(:unlistable_dir) { File.join(repo_dir, '.git', 'objects') }
      let!(:size_before) do
        skip 'POSIX file modes are not supported on Windows' if Gem.win_platform?
        skip 'root bypasses POSIX file modes' if Process.euid.zero?

        repository

        File.write(File.join(unlistable_dir, 'probe.txt'), 'x' * 10)
        repository.repo_size
      end

      before { File.chmod(0, unlistable_dir) }

      after { File.chmod(0o755, unlistable_dir) if File.exist?(unlistable_dir) }

      it 'silently skips the subtree rather than raising' do
        # Find.find swallows the Dir.children failure under its default
        # ignore_error: true, so the total is quietly low rather than an error.
        # This pins that behavior so a change to Find's default is noticed.
        expect(repository.repo_size).to be < size_before
      end
    end

    context 'when given an explicit repository path' do
      let(:options) { { repository: File.join(repo_dir, '.git') } }

      it 'uses the given repository directory' do
        expect(repository.repo).to eq(Pathname.new(File.join(repo_dir, '.git')))
      end
    end

    context 'when a .. in the path comes after a name that does not exist' do
      it 'removes the name as text and opens the repository' do
        expect(Git.open(File.join(repo_dir, 'nosuch', '..')).dir).to eq(Pathname.new(repo_dir).realpath)
      end
    end

    context 'when a .. in the path comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      let(:path) { File.join(link, '..', 'repo') }

      before { init_test_repo(File.join(link_parent, 'repo')) }

      context 'when the symlink points at a directory' do
        # No repository is bound yet, so git itself is asked through a global context. The
        # path goes to git as -C, not as chdir:, because JRuby removes link/.. from the
        # directory a child process starts in.
        let(:git_toplevel) do
          Git::ExecutionContext::Global.new.command_capturing('-C', path, 'rev-parse', '--show-toplevel').stdout
        end

        before { init_test_repo(File.join(real_parent, 'repo')) }

        it 'opens the repository beside the target of the link, as git does for the same path' do
          expect(Git.open(path).dir.to_s).to eq(File.join(real_parent, 'repo')).and eq(git_toplevel)
        end

        it 'binds a :repository given through the same symlink to the directory beside the target' do
          expect(Git.open(path, repository: File.join(path, '.git'))).to have_attributes(
            dir: Pathname.new(File.join(real_parent, 'repo')),
            repo: Pathname.new(File.join(real_parent, 'repo', '.git'))
          )
        end
      end

      context 'when the symlink is dangling' do
        let(:path) { File.join(link_parent, 'broken', '..', 'repo') }

        before { File.symlink(File.join(tree_root, 'gone'), File.join(link_parent, 'broken')) }

        it 'raises ArgumentError with the system error as cause' do
          expect { Git.open(path) }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/) do |error|
              expect(error.cause).to be_a(Errno::ENOENT)
            end
        end
      end

      context 'when the symlink points at itself' do
        let(:path) { File.join(link_parent, 'broken', '..', 'repo') }

        before { File.symlink(File.join(link_parent, 'broken'), File.join(link_parent, 'broken')) }

        # The cause is Errno::ELOOP on MRI and TruffleRuby, and Errno::ENOENT on JRuby
        it 'raises ArgumentError with the system error as cause' do
          expect { Git.open(path) }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/) do |error|
              expect(error.cause).to be_a(SystemCallError)
            end
        end
      end

      context 'when the symlink points at a file' do
        let(:path) { File.join(link_parent, 'broken', '..', 'repo') }

        before do
          File.write(File.join(tree_root, 'plain.txt'), "plain\n")
          File.symlink(File.join(tree_root, 'plain.txt'), File.join(link_parent, 'broken'))
        end

        it 'raises ArgumentError with the system error as cause' do
          expect { Git.open(path) }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/) do |error|
              expect(error.cause).to be_a(Errno::ENOTDIR)
            end
        end
      end
    end

    context 'when a .. in the path comes directly after a junction on Windows',
            skip: unless_windows('A junction') do
      let(:tree_root) { File.realpath(Dir.mktmpdir('junction-tree')) }
      let(:junction) { File.join(tree_root, 'a', 'link') }
      let(:path) { File.join(junction, '..', 'repo') }
      # No repository is bound yet, so git itself is asked through a global context
      let(:git_toplevel) do
        Git::ExecutionContext::Global.new.command_capturing('rev-parse', '--show-toplevel', chdir: path).stdout
      end

      before do
        FileUtils.mkdir_p(File.join(tree_root, 'a', 'real', 'nested'))
        init_test_repo(File.join(tree_root, 'a', 'repo'))
        init_test_repo(File.join(tree_root, 'a', 'real', 'repo'))
        # Ruby has no call that makes a junction, so cmd's built-in mklink does it. A
        # junction is used because, unlike a symlink, it needs no privilege.
        system('cmd', '/c', 'mklink', '/J', junction.tr('/', '\\'),
               File.join(tree_root, 'a', 'real', 'nested').tr('/', '\\'), out: File::NULL, exception: true)
      end

      after do
        Dir.rmdir(junction)
        FileUtils.rm_rf(tree_root)
      end

      it 'opens the repository beside the junction, as git does for the same path' do
        expect(Git.open(path).dir.to_s).to eq(File.join(tree_root, 'a', 'repo')).and eq(git_toplevel)
      end
    end

    context 'when opening a submodule checkout' do
      context 'when the checkout is reached through a symlink and its pointer is relative',
              skip: unless_symlinks('A gitdir pointer reached through a symlink') do
        let(:pointer_root) { File.realpath(Dir.mktmpdir('pointer')) }
        let(:checkout) { File.join(pointer_root, 'super', 'sub') }
        let(:git_dir) { File.join(pointer_root, 'super', '.git', 'modules', 'sub') }
        let(:linked_checkout) { File.join(pointer_root, 'linksub') }
        let(:pointer) { "gitdir: ../.git/modules/sub\n" }

        before do
          FileUtils.mkdir_p(File.dirname(git_dir))
          Git.init(checkout, repository: git_dir, initial_branch: 'main')
          # `git init --separate-git-dir` writes an absolute pointer. A submodule's
          # pointer is relative, and writing it here avoids building a superproject.
          File.write(File.join(checkout, '.git'), pointer)
          File.symlink(checkout, linked_checkout)
        end

        after { FileUtils.rm_rf(pointer_root) }

        it 'follows the pointer from the real directory of the checkout' do
          repository = Git.open(linked_checkout, repository: File.join(linked_checkout, '.git'))

          expect(repository.repo).to eq(Pathname.new(git_dir))
        end

        context 'when the pointer target has a .. directly after a dangling symlink' do
          let(:pointer) { "gitdir: broken/../../.git/modules/sub\n" }

          before { File.symlink(File.join(pointer_root, 'gone'), File.join(checkout, 'broken')) }

          it 'raises Git::Error with the system error as cause' do
            expect { Git.open(checkout, repository: File.join(checkout, '.git')) }
              .to raise_error(Git::Error, /Failed to resolve the gitdir pointer target.*broken/) do |error|
                expect(error.cause).to be_a(Errno::ENOENT)
              end
          end
        end
      end

      context 'with a submodule added at the repository root' do
        let(:submodule_parent_dir) { Dir.mktmpdir('submodule_parent') }
        let(:submodule_dir) { File.join(submodule_parent_dir, 'submodule') }
        let(:main_repo_dir) { File.join(submodule_parent_dir, 'repo') }

        let(:submodule_repo) do
          submodule = init_test_repo(submodule_dir)
          File.write(File.join(submodule_dir, 'README.md'), '# Submodule', mode: 'wb')
          submodule.add('README.md')
          submodule.commit('Add README.md')
          submodule
        end

        before do
          submodule_repo
          main = init_test_repo(main_repo_dir)
          File.write(File.join(main_repo_dir, 'README.md'), '# Main Repository', mode: 'wb')
          main.add('README.md')
          main.commit('Add README.md')

          Dir.chdir(main_repo_dir) do
            system('git', '-c', 'protocol.file.allow=always', 'submodule', 'add', '../submodule', 'submodule',
                   out: File::NULL, err: File::NULL, exception: true)
            system('git', 'commit', '-am', 'Add submodule', out: File::NULL, err: File::NULL, exception: true)
          end
        end

        after { FileUtils.rm_rf(submodule_parent_dir) }

        it "resolves the submodule checkout's HEAD to the submodule's own commit" do
          submodule_checkout = Git.open(File.join(main_repo_dir, 'submodule'))
          expect(submodule_checkout.object('HEAD').sha).to eq(submodule_repo.object('HEAD').sha)
        end
      end

      context 'with a submodule containing a nested subdirectory' do
        let(:submodule_parent_dir) { Dir.mktmpdir('submodule_parent') }
        let(:submodule_dir) { File.join(submodule_parent_dir, 'submodule') }
        let(:main_repo_dir) { File.join(submodule_parent_dir, 'repo') }

        before do
          submodule = init_test_repo(submodule_dir)
          FileUtils.mkdir_p(File.join(submodule_dir, 'subdir'))
          File.write(File.join(submodule_dir, 'subdir', 'README.md'), '# Submodule', mode: 'wb')
          submodule.add('subdir/README.md')
          submodule.commit('Add README.md')

          main = init_test_repo(main_repo_dir)
          File.write(File.join(main_repo_dir, 'README.md'), '# Main Repository', mode: 'wb')
          main.add('README.md')
          main.commit('Add README.md')

          Dir.chdir(main_repo_dir) do
            system('git', '-c', 'protocol.file.allow=always', 'submodule', 'add', '../submodule', 'submodule',
                   out: File::NULL, err: File::NULL, exception: true)
            system('git', 'commit', '-am', 'Add submodule', out: File::NULL, err: File::NULL, exception: true)
          end
        end

        after { FileUtils.rm_rf(submodule_parent_dir) }

        it 'resolves the repository root to the submodule when opened from its subdirectory' do
          submodule_subdir_checkout = Git.open(File.join(main_repo_dir, 'submodule', 'subdir'))
          expect(submodule_subdir_checkout.ls_files.keys).to include('subdir/README.md')
        end
      end
    end
  end

  describe '.bare' do
    subject(:repository) { Git.bare(bare_dir) }

    let(:bare_dir) { Dir.mktmpdir }

    before { Git.init(bare_dir, bare: true) }

    after { FileUtils.rm_rf(bare_dir) }

    it 'has no working directory' do
      expect(repository.dir).to be_nil
    end

    it 'exposes the bare repository directory through #repo' do
      expect(repository.repo).to eq(Pathname.new(bare_dir))
    end

    it 'reports a positive repository size through #repo_size' do
      expect(repository.repo_size).to be > 0
    end

    context 'when a .. in the path comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      before { Git.init(File.join(real_parent, 'bare.git'), bare: true, initial_branch: 'main') }

      it 'binds to the repository beside the target of the link' do
        expect(Git.bare(File.join(link, '..', 'bare.git')).repo)
          .to eq(Pathname.new(File.join(real_parent, 'bare.git')))
      end
    end

    context 'when the path is a relative gitdir pointer file reached through a symlink',
            skip: unless_symlinks('A gitdir pointer reached through a symlink') do
      let(:pointer_root) { File.realpath(Dir.mktmpdir('pointer')) }
      let(:checkout) { File.join(pointer_root, 'super', 'sub') }
      let(:git_dir) { File.join(pointer_root, 'super', '.git', 'modules', 'sub') }
      let(:linked_checkout) { File.join(pointer_root, 'linksub') }

      before do
        FileUtils.mkdir_p(File.dirname(git_dir))
        Git.init(checkout, repository: git_dir, initial_branch: 'main')
        # `git init --separate-git-dir` writes an absolute pointer. A submodule's
        # pointer is relative, and writing it here avoids building a superproject.
        File.write(File.join(checkout, '.git'), "gitdir: ../.git/modules/sub\n")
        File.symlink(checkout, linked_checkout)
      end

      after { FileUtils.rm_rf(pointer_root) }

      it 'follows the pointer from the real directory of the pointer file' do
        expect(Git.bare(File.join(linked_checkout, '.git')).repo).to eq(Pathname.new(git_dir))
      end
    end

    context 'with :index option' do
      subject(:repository) { Git.bare(bare_dir, index: scratch_index) }

      let(:source_dir) { Dir.mktmpdir }
      let(:scratch_dir) { Dir.mktmpdir }
      let(:scratch_index) { File.join(scratch_dir, 'scratch.index') }

      before do
        source = init_test_repo(source_dir)
        File.write(File.join(source_dir, 'README.md'), '# Test', mode: 'wb')
        source.add('README.md')
        source.commit('Initial commit')
        source.push(bare_dir, 'main')
      end

      after do
        FileUtils.rm_rf(source_dir)
        FileUtils.rm_rf(scratch_dir)
      end

      it 'uses the given index path' do
        expect(repository.index).to eq(Pathname.new(scratch_index))
      end

      it 'reads and writes trees through the given index without touching the repository index' do
        repository.read_tree('main')
        tree_sha = repository.write_tree

        expect(tree_sha).to match(/\A\h{40,64}\z/)
        expect(File).to exist(scratch_index)
        expect(File).not_to exist(File.join(bare_dir, 'index'))
      end
    end
  end

  describe '.clone' do
    subject(:repository) { Git.clone(source_dir, clone_dir) }

    let(:source_dir) { Dir.mktmpdir }
    let(:parent_dir) { Dir.mktmpdir }
    let(:clone_dir) { File.join(parent_dir, 'cloned') }

    before do
      source = init_test_repo(source_dir)
      File.write(File.join(source_dir, 'README.md'), '# Test', mode: 'wb')
      source.add('README.md')
      source.commit('Initial commit')
    end

    after do
      FileUtils.rm_rf(source_dir)
      FileUtils.rm_rf(parent_dir)
    end

    it 'sets #dir to the cloned working directory' do
      expect(repository.dir).to be_a(Pathname)
      expect(repository.dir.directory?).to be(true)
    end

    it 'sets #repo to the .git directory inside the clone' do
      expect(repository.repo).to be_a(Pathname)
      expect(repository.repo.directory?).to be(true)
    end

    it 'sets #index to the index file inside .git' do
      expect(repository.index).to eq(repository.repo.join('index'))
    end

    context 'when a .. in the directory comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      it 'clones beside the target of the link, where git clones for the same path' do
        repository = Git.clone(source_dir, File.join(link, '..', 'cloned'))

        expect(repository.dir).to eq(Pathname.new(File.join(real_parent, 'cloned')))
        expect(Dir.children(link_parent)).to contain_exactly('link', 'real')
      end

      it 'clones a bare repository beside the target of the link' do
        repository = Git.clone(source_dir, File.join(link, '..', 'cloned.git'), bare: true)

        expect(repository.repo).to eq(Pathname.new(File.join(real_parent, 'cloned.git')))
        expect(Dir.children(link_parent)).to contain_exactly('link', 'real')
      end

      it 'clones beside the target of a symlinked :chdir when the directory starts with ..' do
        repository = Git.clone(source_dir, File.join('..', 'cloned'), chdir: link)

        expect(repository.dir).to eq(Pathname.new(File.join(real_parent, 'cloned')))
        expect(Dir.children(link_parent)).to contain_exactly('link', 'real')
      end

      context 'when the symlink is dangling' do
        before { File.symlink(File.join(tree_root, 'gone'), File.join(link_parent, 'broken')) }

        it 'raises ArgumentError with the system error as cause' do
          expect { Git.clone(source_dir, File.join(link_parent, 'broken', '..', 'cloned')) }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/) do |error|
              expect(error.cause).to be_a(Errno::ENOENT)
            end
        end

        it 'creates nothing, because it raises before git runs' do
          expect { Git.clone(source_dir, File.join(link_parent, 'broken', '..', 'cloned')) }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/)
          expect(Dir.children(link_parent)).to contain_exactly('broken', 'link', 'real')
        end
      end
    end

    context 'when a .. in the directory comes after a name that does not exist' do
      it 'creates only the directory the path names' do
        Git.clone(source_dir, File.join(parent_dir, 'nosuch', '..', 'cloned'))

        expect(Dir.children(parent_dir)).to contain_exactly('cloned')
      end
    end

    context 'when cloning as bare' do
      let(:bare_clone_dir) { File.join(parent_dir, 'cloned.git') }

      subject(:repository) { Git.clone(source_dir, bare_clone_dir, bare: true) }

      it 'has no working directory' do
        expect(repository.dir).to be_nil
      end

      it 'sets #repo to the bare repository directory' do
        expect(repository.repo).to be_a(Pathname)
        expect(repository.repo.directory?).to be(true)
      end
    end

    context 'with :chdir option' do
      let(:chdir_dir) { Dir.mktmpdir }

      after { FileUtils.rm_rf(chdir_dir) }

      subject(:repository) { Git.clone(source_dir, 'my-clone', chdir: chdir_dir) }

      it 'sets #dir to the clone subdirectory within chdir' do
        expected_path = File.join(chdir_dir, 'my-clone')
        expect(repository.dir).to eq(Pathname.new(expected_path))
      end

      context 'with a ~-prefixed directory' do
        include_context 'with a temporary home directory'

        subject(:repository) { Git.clone(source_dir, '~/scratch', chdir: chdir_dir) }

        it 'creates the clone under the home directory and returns it' do
          expect(repository.dir).to eq(Pathname.new(File.join(home_dir, 'scratch')))
          expect(repository.repo.directory?).to be(true)
        end

        it 'does not create a directory named ~ under :chdir' do
          repository
          expect(Dir.exist?(File.join(chdir_dir, '~'))).to be(false)
        end
      end

      context 'with a ~-prefixed :chdir' do
        include_context 'with a temporary home directory'

        subject(:repository) { Git.clone(source_dir, 'my-clone', chdir: '~/work') }

        before { Dir.mkdir(File.join(home_dir, 'work')) }

        it 'runs git in the directory under the home directory and returns the clone' do
          expect(repository.dir).to eq(Pathname.new(File.join(home_dir, 'work', 'my-clone')))
          expect(repository.repo.directory?).to be(true)
        end
      end
    end

    context 'with :index option' do
      let(:custom_index) { File.join(parent_dir, 'custom.index') }

      subject(:repository) { Git.clone(source_dir, clone_dir, index: custom_index) }

      it 'uses the given index path' do
        expect(repository.index).to eq(Pathname.new(custom_index))
      end
    end

    context 'with :repository option (separate git dir)' do
      let(:separate_git_dir) { File.join(Dir.mktmpdir, 'separate-git') }

      after { FileUtils.rm_rf(File.dirname(separate_git_dir)) }

      subject(:repository) { Git.clone(source_dir, clone_dir, repository: separate_git_dir) }

      it 'sets #repo to the separate git directory' do
        expect(repository.repo).to eq(Pathname.new(separate_git_dir).realpath)
      end

      it 'creates a .git gitfile in the worktree pointing at the separate git dir' do
        repository
        gitfile = File.join(File.realpath(clone_dir), '.git')
        expect(File).to be_file(gitfile)
        expect(File.read(gitfile)).to start_with('gitdir:')
      end
    end

    context 'with a ~-prefixed :repository option' do
      include_context 'with a temporary home directory'

      subject(:repository) { Git.clone(source_dir, clone_dir, repository: '~/separate-git') }

      it 'creates the separate git directory under the home directory' do
        expect(repository.repo).to eq(Pathname.new(File.join(home_dir, 'separate-git')))
      end
    end
  end

  describe '.init' do
    subject(:repository) { Git.init(init_dir) }

    let(:init_dir) { Dir.mktmpdir }

    after { FileUtils.rm_rf(init_dir) }

    it 'sets #dir to the initialized working directory' do
      expect(repository.dir).to be_a(Pathname)
      expect(repository.dir.directory?).to be(true)
    end

    it 'sets #repo to the .git directory' do
      expect(repository.repo).to be_a(Pathname)
      expect(repository.repo.directory?).to be(true)
    end

    it 'sets #index to the index path inside .git' do
      expect(repository.index).to eq(repository.repo.join('index'))
    end

    context 'when a .. in the directory comes directly after a symlink',
            skip: unless_symlinks('A .. directly after a symlink') do
      include_context 'in a directory tree with a symlink'

      it 'creates the repository beside the target of the link, where git creates it for the same path' do
        repository = Git.init(File.join(link, '..', 'new'), initial_branch: 'main')

        expect(repository.dir).to eq(Pathname.new(File.join(real_parent, 'new')))
        expect(repository.repo.directory?).to be(true)
        expect(Dir.children(link_parent)).to contain_exactly('link', 'real')
      end

      it 'creates a bare repository beside the target of the link' do
        repository = Git.init(File.join(link, '..', 'new.git'), bare: true, initial_branch: 'main')

        expect(repository.repo).to eq(Pathname.new(File.join(real_parent, 'new.git')))
        expect(Dir.children(link_parent)).to contain_exactly('link', 'real')
      end

      context 'when the symlink is dangling' do
        before { File.symlink(File.join(tree_root, 'gone'), File.join(link_parent, 'broken')) }

        it 'raises ArgumentError with the system error as cause' do
          expect { Git.init(File.join(link_parent, 'broken', '..', 'new'), initial_branch: 'main') }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/) do |error|
              expect(error.cause).to be_a(Errno::ENOENT)
            end
        end

        it 'creates nothing, because it raises before git runs' do
          expect { Git.init(File.join(link_parent, 'broken', '..', 'new'), initial_branch: 'main') }
            .to raise_error(ArgumentError, /Failed to resolve the working directory.*broken/)
          expect(Dir.children(link_parent)).to contain_exactly('broken', 'link', 'real')
        end
      end
    end

    context 'when a .. in the directory comes after a name that does not exist' do
      it 'creates only the directory the path names' do
        Git.init(File.join(init_dir, 'a', '..', 'b'), initial_branch: 'main')

        expect(Dir.children(init_dir)).to contain_exactly('b')
      end
    end

    context 'with :bare option' do
      let(:bare_dir) { Dir.mktmpdir }

      after { FileUtils.rm_rf(bare_dir) }

      subject(:repository) { Git.init(bare_dir, bare: true) }

      it 'has no working directory' do
        expect(repository.dir).to be_nil
      end

      it 'sets #repo to the bare repository directory' do
        expect(repository.repo).to be_a(Pathname)
        expect(repository.repo.directory?).to be(true)
      end
    end

    context 'with :separate_git_dir option' do
      let(:separate_git_dir) { File.join(init_dir, 'git-objects') }

      subject(:repository) { Git.init(init_dir, separate_git_dir: separate_git_dir) }

      it 'stores the .git data in the separate directory' do
        expect(repository.repo).to eq(Pathname.new(separate_git_dir))
      end

      it 'writes a gitfile pointer in the working directory' do
        repository
        gitfile = File.join(init_dir, '.git')
        expect(File.file?(gitfile)).to be(true)
        expect(File.read(gitfile)).to match(/\Agitdir:/)
      end
    end

    context 'with a relative :repository option' do
      subject(:repository) { Dir.chdir(init_dir) { Git.init('worktree', repository: 'separate.git') } }

      it 'sets #repo to the directory git created relative to the process working directory' do
        expect(repository.repo).to eq(Pathname.new(File.join(File.realpath(init_dir), 'separate.git')))
        expect(repository.repo.directory?).to be(true)
      end
    end

    context 'with a ~-prefixed directory' do
      include_context 'with a temporary home directory'

      subject(:repository) { Dir.chdir(init_dir) { Git.init('~/scratch') } }

      it 'creates the repository under the home directory and returns it' do
        expect(repository.dir).to eq(Pathname.new(File.join(home_dir, 'scratch')))
        expect(repository.repo.directory?).to be(true)
      end

      it 'does not create a directory named ~ in the process working directory' do
        repository
        expect(Dir.exist?(File.join(init_dir, '~'))).to be(false)
      end

      it 'can be reopened with Git.open and the same ~-prefixed path' do
        repository
        expect(Git.open('~/scratch').dir).to eq(Pathname.new(File.join(home_dir, 'scratch')))
      end
    end

    context 'with a ~-prefixed :repository option' do
      include_context 'with a temporary home directory'

      subject(:repository) { Dir.chdir(init_dir) { Git.init('worktree', repository: '~/sep.git') } }

      it 'creates the git directory under the home directory and returns a repository bound to it' do
        expect(repository.repo).to eq(Pathname.new(File.join(home_dir, 'sep.git')))
        expect(repository.repo.directory?).to be(true)
      end
    end

    context 'with :initial_branch option' do
      subject(:repository) { Git.init(init_dir, initial_branch: 'trunk') }

      it 'initializes with the specified branch name' do
        head_content = File.read(File.join(repository.repo.to_s, 'HEAD'))
        expect(head_content).to include('trunk')
      end
    end
  end

  describe '.export' do
    subject(:export) { Git.export(source_dir, export_dir, options) }

    let(:source_dir) { Dir.mktmpdir }
    let(:parent_dir) { Dir.mktmpdir }
    let(:export_dir) { File.join(parent_dir, 'exported') }
    let(:options) { {} }
    let(:source) { init_test_repo(source_dir) }

    # Dir.children lists dotfiles, so an expected list that omits '.git' also
    # asserts that the .git directory was removed from the export.
    let(:exported_entries) { Dir.children(export_dir).sort }

    before do
      commit_file(source, 'a.txt', 'Initial commit')
      source.tag_create('v1.0.0')
      source.tag_create('v2.0.0', annotate: true, message: 'Release 2.0.0')

      source.branch_new('topic')
      source.checkout('topic')
      commit_file(source, 'topic.txt', 'Topic commit')

      source.checkout('main')
      commit_file(source, 'b.txt', 'Second commit')
    end

    after do
      FileUtils.rm_rf(source_dir)
      FileUtils.rm_rf(parent_dir)
    end

    def commit_file(repo, name, message)
      File.write(File.join(source_dir, name), name, mode: 'wb')
      repo.add(name)
      repo.commit(message)
    end

    context 'without :branch' do
      it 'exports the tree of the default branch' do
        export
        expect(exported_entries).to eq(['a.txt', 'b.txt'])
      end
    end

    # :remote was Git.clone's v4.x name for :origin. Git.export used to drop it
    # silently; it now reaches Git.clone's option validation like any other
    # unsupported option.
    context 'with :remote' do
      let(:options) { { remote: 'upstream' } }

      it 'raises ArgumentError naming the unsupported option' do
        expect { export }.to raise_error(ArgumentError, /Unsupported options: :remote/)
      end
    end

    # :branch is forwarded to `git clone --branch`, which looks up a ref name the
    # remote advertises. Branch short names and tag names resolve; full ref paths,
    # SHAs, and revision expressions do not.
    context 'with :branch set to a branch short name' do
      let(:options) { { branch: 'topic' } }

      it 'exports the tree of that branch' do
        export
        expect(exported_entries).to eq(['a.txt', 'topic.txt'])
      end
    end

    context 'with :branch set to a lightweight tag' do
      let(:options) { { branch: 'v1.0.0' } }

      it 'exports the tree the tag points at' do
        export
        expect(exported_entries).to eq(['a.txt'])
      end
    end

    context 'with :branch set to an annotated tag' do
      let(:options) { { branch: 'v2.0.0' } }

      it 'exports the tree the tag points at' do
        export
        expect(exported_entries).to eq(['a.txt'])
      end
    end

    context 'with :branch set to a full ref path' do
      let(:options) { { branch: 'refs/tags/v1.0.0' } }

      it 'raises Git::FailedError' do
        expect { export }.to raise_error(Git::FailedError, /not found in upstream origin/)
      end

      it 'leaves no export directory behind' do
        expect { export }.to raise_error(Git::FailedError)
        expect(File.exist?(export_dir)).to be(false)
      end
    end

    context 'with :branch set to a commit SHA' do
      let(:options) { { branch: source.rev_parse('HEAD') } }

      it 'raises Git::FailedError' do
        expect { export }.to raise_error(Git::FailedError, /not found in upstream origin/)
      end
    end

    # A SHA is reachable through :revision (`git clone --revision`, git 2.49+),
    # which export forwards to clone the same way it forwards :branch.
    context 'with :revision set to a commit SHA', skip: unless_git('2.49.0', 'git clone --revision') do
      let(:options) { { revision: source.rev_parse('topic') } }

      it 'exports the tree of that commit' do
        export
        expect(exported_entries).to eq(['a.txt', 'topic.txt'])
      end
    end

    # The removal is stubbed rather than blocked with chmod: a permission-based
    # setup behaves differently on Windows and silently no-ops when the suite
    # runs as root. Only the export's own call is stubbed; the cleanup in the
    # `after` hook goes through FileUtils.rm_rf, which calls rm_r with keywords.
    context 'when the .git directory cannot be removed' do
      before do
        allow(FileUtils).to receive(:rm_r).and_call_original
        allow(FileUtils).to receive(:rm_r).with(end_with('.git')).and_raise(Errno::EACCES, 'objects/pack')
      end

      it 'raises Git::Error saying the exported files are in place' do
        expect { export }.to raise_error(
          Git::Error, /the exported files are in place, but part of the repository remains/
        )
      end

      it 'leaves the exported files in place next to the .git remnant' do
        expect { export }.to raise_error(Git::Error)
        expect(exported_entries).to eq(['.git', 'a.txt', 'b.txt'])
      end
    end
  end
end
