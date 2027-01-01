# frozen_string_literal: true

require 'git/commands/rev_parse'
require 'git/errors'
require 'git/execution_context'
require 'git/execution_context/global'
require 'git/system_call_guard'

module Git
  # Resolves and normalizes the filesystem paths that locate a Git repository
  #
  # `PathResolver` is the single home for the path-resolution logic used by the
  # `Git` factory methods ({Git.open}, {Git.bare}, {Git.init}, and {Git.clone}).
  # It computes the absolute working-directory, repository (`.git`), and index
  # paths from the caller-supplied values, following the same rules Git itself
  # uses (including gitdir-pointer files for submodules and linked worktrees).
  #
  # A relative path given by the caller is expanded against the process working
  # directory, as git does for a path on its command line. Only the defaults are
  # derived from the layout: an omitted repository is `<working_directory>/.git`
  # and an omitted index is `<repository>/index`.
  #
  # A `..` is removed as text, except directly after a symlink on Linux and
  # macOS, where it steps out of the link's real target as it does for git and
  # the operating system (ADR-0012).
  #
  # {.absolute_path} is the exception: it is for an external file, a file or
  # directory the caller names for git to read or write, not for a path that locates
  # a repository, and it changes nothing but the start of the path (ADR-0013).
  #
  # @api private
  #
  module PathResolver # rubocop:disable Metrics/ModuleLength
    # The {Git::Error} message when a working directory path cannot be expanded
    WORKING_DIRECTORY_MESSAGE = 'Failed to resolve the working directory'

    # The {Git::Error} message when a repository directory path cannot be expanded
    REPOSITORY_MESSAGE = 'Failed to resolve the repository directory'

    # The {Git::Error} message when an index file path cannot be expanded
    INDEX_MESSAGE = 'Failed to resolve the index file'

    # The {Git::Error} message when the `:chdir` option of `Git.clone` cannot be expanded
    CHDIR_MESSAGE = 'Failed to resolve the chdir directory'

    # The {Git::Error} message when the target of a gitdir pointer file cannot be resolved
    GITDIR_POINTER_TARGET_MESSAGE = 'Failed to resolve the gitdir pointer target'

    module_function

    # Resolve and normalize the paths that locate a Git repository
    #
    # Returns a new hash containing the resolved absolute paths for:
    #   * `:working_directory` — the working tree root (`nil` for bare repos)
    #   * `:repository` — the `.git` directory
    #   * `:index` — the index file
    #
    # This method does not mutate any inputs.
    #
    # @example Resolve paths for a working tree
    #   Git::PathResolver.resolve_paths(working_directory: '/repo')
    #   #=> { working_directory: '/repo', repository: '/repo/.git', index: '/repo/.git/index' }
    #
    # @param working_directory [String, nil] the working directory path
    #
    # @param repository [String, nil] the repository (`.git`) directory path
    #
    # @param index [String, nil] the index file path
    #
    # @param bare [Boolean] whether this is a bare repository
    #
    # @return [Hash{Symbol => (String, nil)}] a hash with `:working_directory`,
    #   `:repository`, and `:index` keys
    #
    # @raise [ArgumentError] if a `..` in a path comes directly after a symlink
    #   that cannot be followed
    #
    # @raise [Git::Error] if the repository path is a gitdir pointer file that
    #   cannot be read, or whose target cannot be resolved
    #
    def resolve_paths(working_directory: nil, repository: nil, index: nil, bare: false)
      working_dir = resolve_working_directory(working_directory, bare: bare)
      repo_path = resolve_repository(repository, working_dir)
      index_path = resolve_index(index, repo_path)

      {
        working_directory: working_dir,
        repository: repo_path,
        index: index_path
      }
    end

    # Find the root of the working tree that contains `working_dir`
    #
    # Runs `git rev-parse --show-toplevel` from `working_dir` to locate the
    # top-level directory of the working tree.
    #
    # @example Find the worktree root from a subdirectory
    #   Git::PathResolver.root_of_worktree('/repo/subdir') #=> '/repo'
    #
    # @param working_dir [String] a path inside the working tree
    #
    # @param binary_path [String, :use_global_config] path to the git binary
    #
    #   Controls which git binary is invoked during root detection. Defaults to
    #   `:use_global_config`, which resolves to `Git.config.binary_path`.
    #
    # @param git_ssh [String, nil, :use_global_config] the SSH wrapper path
    #
    #   Forwarded as `GIT_SSH`. Defaults to `:use_global_config`.
    #
    # @return [String] the absolute path to the root of the working tree
    #
    # @raise [ArgumentError] if `working_dir` does not exist, is not a
    #   directory, or is not inside a git working tree, or if a `..` in it
    #   comes directly after a symlink that cannot be followed
    #
    # @raise [Git::Error] if the git binary cannot be found or fails to launch, or
    #   if `working_dir` cannot be expanded to an absolute path
    #
    def root_of_worktree(working_dir, binary_path: :use_global_config, git_ssh: :use_global_config)
      expanded_dir = expand_path(working_dir, 'Failed to expand the working directory path')
      raise ArgumentError, "'#{working_dir}' does not exist or is not a directory" unless Dir.exist?(expanded_dir)

      execute_rev_parse_toplevel(expanded_dir, binary_path: binary_path, git_ssh: git_ssh)
    end

    # Run `git rev-parse --show-toplevel` from `working_dir` and return stdout
    #
    # @param working_dir [String] the absolute path of a directory inside the
    #   working tree
    #
    # @param binary_path [String, :use_global_config] path to the git binary
    #
    # @param git_ssh [String, nil, :use_global_config] the SSH wrapper path
    #
    # @return [String] the top-level directory reported by git
    #
    # @raise [ArgumentError] if `working_dir` is not inside a git working tree
    #
    # @raise [Git::Error] if the git binary cannot be found or fails to launch
    #
    # @api private
    #
    def execute_rev_parse_toplevel(working_dir, binary_path: :use_global_config, git_ssh: :use_global_config)
      execution_context = Git::ExecutionContext::Global.new(binary_path: binary_path, git_ssh: git_ssh)

      Git::Commands::RevParse.new(execution_context).call(show_toplevel: true, chdir: working_dir).stdout
    rescue Git::FailedError
      raise ArgumentError, "'#{working_dir}' is not in a git working tree"
    end
    private_class_method :execute_rev_parse_toplevel

    # Resolve the working directory path
    #
    # @param path [String, nil] the working directory path or `nil`
    #
    # @param bare [Boolean] whether this is a bare repository
    #
    # @return [String, nil] the absolute path, or `nil` for bare repos
    #
    # @raise [ArgumentError] if a `..` in the path comes directly after a
    #   symlink that cannot be followed
    #
    # @raise [Git::Error] if the path cannot be expanded, which happens when the
    #   process working directory has been removed
    #
    # @api private
    #
    def resolve_working_directory(path, bare:)
      return nil if bare

      expand_path(path, WORKING_DIRECTORY_MESSAGE)
    end
    private_class_method :resolve_working_directory

    # Resolve the repository (`.git`) directory path
    #
    # Handles the gitdir-pointer file case for submodules and linked worktrees.
    #
    # @param path [String, nil] the repository path or `nil`
    #
    # @param working_dir [String, nil] the working directory whose `.git` is the
    #   default when `path` is `nil`, or `nil` for a bare repository, whose
    #   default is the process working directory
    #
    # @return [String] the absolute path to the repository
    #
    # @raise [ArgumentError] if a `..` in the path comes directly after a
    #   symlink that cannot be followed
    #
    # @raise [Git::Error] if the path cannot be expanded, which happens when the
    #   process working directory has been removed, or if a gitdir pointer file
    #   cannot be read or its target cannot be resolved
    #
    # @api private
    #
    def resolve_repository(path, working_dir)
      initial_path =
        if working_dir && path.nil?
          File.join(working_dir, '.git')
        else
          expand_path(path, REPOSITORY_MESSAGE)
        end

      resolve_gitdir_pointer(initial_path)
    end
    private_class_method :resolve_repository

    # Resolve gitdir-pointer files used by submodules and linked worktrees
    #
    # If `path` points to a file containing `"gitdir: <path>"`, returns the
    # resolved target path. Otherwise returns `path` unchanged.
    #
    # @param path [String] the path to check
    #
    # @return [String] the resolved absolute path
    #
    # @raise [Git::Error] if `path` is a file that cannot be read, or if the
    #   pointer target has a `..` directly after a symlink that cannot be
    #   followed
    #
    # Relative pointer targets are resolved from the directory containing the
    # pointer file itself, matching git's pointer-file semantics. A `..` in the
    # target is resolved as {.resolve_path} does, so a pointer file reached
    # through a symlinked directory leads to the real git directory.
    #
    # @api private
    #
    def resolve_gitdir_pointer(path)
      return path unless File.file?(path)

      gitdir_content = Git::SystemCallGuard.call('Failed to read the gitdir pointer file') { File.read(path) }.strip
      return path unless gitdir_content.start_with?('gitdir: ')

      gitdir_path = gitdir_content.sub(/\Agitdir: /, '')
      Git::SystemCallGuard.call(GITDIR_POINTER_TARGET_MESSAGE) { resolve_path(gitdir_path, File.dirname(path)) }
    end
    private_class_method :resolve_gitdir_pointer

    # Resolve the index file path
    #
    # @param path [String, nil] the index path or `nil`
    #
    # @param repository [String] the repository directory whose `index` is the
    #   default when `path` is `nil`
    #
    # @return [String] the absolute path to the index file
    #
    # @raise [ArgumentError] if a `..` in the path comes directly after a
    #   symlink that cannot be followed
    #
    # @raise [Git::Error] if the path cannot be expanded, which happens when the
    #   process working directory has been removed
    #
    # @api private
    #
    def resolve_index(path, repository)
      return File.join(repository, 'index') unless path

      expand_path(path, INDEX_MESSAGE)
    end
    private_class_method :resolve_index

    # Expand a path a repository is bound to into an absolute path
    #
    # Follows `File.expand_path`: `~` is the home directory, a relative path is
    # joined onto `base` (or onto the process working directory when `base` is
    # `nil`), `.` and `..` are normalized, and an absolute path is unchanged.
    #
    # One case differs, on Linux and macOS: a `..` directly after a symlink
    # steps out of the link's real target, as it does for git and the operating
    # system, where `File.expand_path` removes the link's name as text. The
    # result is then physical up to that link, because every symlink before it
    # is resolved too. A `..` after any other name is removed as text. On
    # Windows the operating system applies `..` by text, so the result is that
    # of `File.expand_path` (ADR-0012).
    #
    # @example Expand a relative path against the process working directory
    #   Git::PathResolver.expand_path('repo', 'Failed to resolve the working directory')
    #   #=> '/current/dir/repo'
    #
    # @example Expand a relative path against another directory
    #   Git::PathResolver.expand_path('repo', 'Failed to resolve the working directory', base: '/output')
    #   #=> '/output/repo'
    #
    # @example Step out of a symlink's target, with /a/link pointing at /a/real/nested
    #   Git::PathResolver.expand_path('/a/link/../repo', 'Failed to resolve the working directory')
    #   #=> '/a/real/repo'
    #
    # @param path [String, Pathname, nil] the path to expand, or `nil` for
    #   `base` itself
    #
    # @param message [String] the start of the message of the {Git::Error} or
    #   `ArgumentError` raised when the expansion fails
    #
    # @param base [String, Pathname, nil] the directory a relative `path` is
    #   expanded against, or `nil` for the process working directory
    #
    #   It must already be resolved by this method: a `..` in `base` is removed
    #   as text, whatever comes before it.
    #
    # @return [String] the absolute path, with no `..` left in it
    #
    # @raise [ArgumentError] if `~` cannot be expanded because no home directory
    #   can be determined, or if the path begins with `~user` for a user that
    #   does not exist
    #
    # @raise [ArgumentError] if a `..` comes directly after a symlink that
    #   cannot be followed: a dangling link, a looping link, a link to a file,
    #   or a link whose target cannot be reached or searched. The operating
    #   system's error is the `cause`.
    #
    # @raise [Git::Error] if the path cannot be expanded, which happens when the
    #   process working directory has been removed
    #
    # @api private
    #
    def expand_path(path, message, base: nil)
      path ||= '.'
      dir, names = Git::SystemCallGuard.call(message) { expand_head(path, base) }
      step_through(dir, names)
    rescue SystemCallError => e
      raise ArgumentError, "#{message} (#{File.path(path).inspect}): #{e.message}"
    end

    # Expand a path as {.expand_path} does, leaving every `SystemCallError` to the caller
    #
    # For a caller that already runs inside {Git::SystemCallGuard}, or that
    # wraps this call in a guard of its own, so one guard converts both a
    # removed process working directory and a link that cannot be followed.
    #
    # @example Resolve a path inside a guard
    #   Git::SystemCallGuard.call('Failed to write the archive') do
    #     Git::PathResolver.resolve_path('/a/link/../out.zip') #=> '/a/real/out.zip'
    #   end
    #
    # @param path [String, Pathname] the path to expand
    #
    # @param base [String, Pathname, nil] the directory a relative `path` is
    #   expanded against, or `nil` for the process working directory; it must
    #   already be resolved, as for {.expand_path}
    #
    # @return [String] the absolute path, with no `..` left in it
    #
    # @raise [ArgumentError] if `~` cannot be expanded because no home directory
    #   can be determined, or if the path begins with `~user` for a user that
    #   does not exist
    #
    # @raise [SystemCallError] if the process working directory has been
    #   removed, or if a `..` comes directly after a symlink that cannot be
    #   followed
    #
    # @api private
    #
    def resolve_path(path, base = nil)
      step_through(*expand_head(path, base))
    end

    # Make the path of an external file absolute without changing the rest of it
    #
    # An external file is a file or directory the caller names for git to read or
    # write. Its path is relative to the process working directory, whatever
    # directory git runs in or moves to (ADR-0013). Unlike {.expand_path}, which is
    # for the paths a repository is bound to, `~` is not expanded, and on Linux and
    # macOS a `..` and a trailing separator are left for the operating system to
    # apply.
    #
    # Windows applies `..` by text and has absolute paths with no drive and drive
    # paths that are relative, so `File.absolute_path` makes the path absolute
    # there.
    #
    # @example Name a file in the process working directory
    #   Git::PathResolver.absolute_path('link/../fix.patch', 'Failed to resolve the patch file')
    #   #=> '/current/dir/link/../fix.patch'
    #
    # @param path [String, Pathname] the path to make absolute
    #
    # @param message [String] the start of the message of the {Git::Error} or
    #   `ArgumentError` raised when the path cannot be made absolute
    #
    # @return [String] the absolute path, in UTF-8 on Windows and in the encoding of
    #   `path` elsewhere
    #
    # @raise [ArgumentError] if the platform is Windows and `path` cannot be
    #   converted to UTF-8
    #
    # @raise [Git::Error] if `path` is relative and the process working directory
    #   has been removed
    #
    # @api private
    #
    def absolute_path(path, message)
      path = File.path(path)
      Git::SystemCallGuard.call(message) do
        Gem.win_platform? ? File.absolute_path(utf8_path(path)) : join_to_working_directory(path)
      end
    rescue EncodingError => e
      raise ArgumentError, "#{message} (#{path.inspect}): #{e.message}"
    end

    # Join a relative path to the process working directory
    #
    # The two are joined as bytes, because strings with incompatible encodings
    # cannot be joined when neither is ASCII. A filename is bytes to the operating
    # system, so the result names the same file. `File.join` is not used, because on
    # JRuby it changes the non-ASCII bytes of a binary string
    # (https://github.com/jruby/jruby/issues/9880).
    #
    # @param path [String] the path to join
    #
    # @return [String] the absolute path, or `path` itself when it is absolute
    #
    # @raise [SystemCallError] if the process working directory has been removed
    #
    # @api private
    #
    def join_to_working_directory(path)
      return path if path.start_with?('/')

      "#{Dir.pwd.b.chomp('/')}/#{path.b}".force_encoding(path.encoding)
    end
    private_class_method :join_to_working_directory

    # Convert a Windows path to UTF-8
    #
    # `File.absolute_path` returns the path in the encoding of its argument, and
    # silently names a different file when that encoding cannot represent the
    # process working directory. A binary path is read as UTF-8, as Ruby reads it
    # when it opens the file.
    #
    # @param path [String] the path to convert
    #
    # @return [String] the path in UTF-8
    #
    # @raise [EncodingError] if the path cannot be converted
    #
    # @api private
    #
    def utf8_path(path)
      return path.dup.force_encoding(Encoding::UTF_8) if path.encoding == Encoding::BINARY

      path.encode(Encoding::UTF_8)
    end
    private_class_method :utf8_path

    # Expand a path up to its first `..`
    #
    # This is the only step that reads the process working directory. On
    # Windows, and for a path with no `..`, the whole path is expanded and no
    # names are left to step through.
    #
    # @param path [String, Pathname] the path to expand
    #
    # @param base [String, Pathname, nil] the directory a relative `path` is
    #   expanded against, or `nil` for the process working directory
    #
    # @return [Array(String, Array<String>)] the absolute directory before the
    #   first `..`, and the names from that `..` on
    #
    # @raise [ArgumentError] if `~` cannot be expanded
    #
    # @raise [SystemCallError] if the process working directory has been removed
    #
    # @api private
    #
    def expand_head(path, base)
      head, names = Gem.win_platform? ? [path, []] : split_at_first_parent_reference(File.path(path))
      [File.expand_path(head, base), names]
    end
    private_class_method :expand_head

    # Split a path into the part before its first `..` and the names from there on
    #
    # The path is split on its bytes, because `String#split` raises on a
    # filename that is not valid in its encoding.
    #
    # @param path [String] the path to split
    #
    # @return [Array(String, Array<String>)] the path before the first `..` and
    #   the names from that `..` on, or the whole path and no names when it has
    #   no `..`
    #
    # @api private
    #
    def split_at_first_parent_reference(path)
      names = path.b.split('/', -1).map { |name| name.force_encoding(path.encoding) }
      index = names.index('..')
      return [path, []] if index.nil?

      head = names.first(index).join('/')
      [head.empty? && path.start_with?('/') ? '/' : head, names.drop(index)]
    end
    private_class_method :split_at_first_parent_reference

    # Apply each remaining name of a path to a directory, in order
    #
    # @param dir [String] the absolute directory to start from
    #
    # @param names [Array<String>] the path components still to apply
    #
    # @return [String] the absolute path
    #
    # @raise [SystemCallError] if a `..` comes directly after a symlink that
    #   cannot be followed
    #
    # @api private
    #
    def step_through(dir, names)
      names.reduce(dir) { |current, name| step_into(current, name) }
    end
    private_class_method :step_through

    # Apply one path component to a directory
    #
    # @param dir [String] the absolute directory the component is applied to
    #
    # @param name [String] the component: a name, `..`, `.`, or the empty
    #   string a doubled or trailing separator leaves
    #
    # @return [String] the absolute path
    #
    # @raise [SystemCallError] if `name` is `..` and `dir` is a symlink that
    #   cannot be followed
    #
    # @api private
    #
    def step_into(dir, name)
      case name
      when '..' then File.dirname(directory_to_leave(dir))
      when '', '.' then dir
      else File.join(dir, name)
      end
    end
    private_class_method :step_into

    # Find the directory a `..` steps out of
    #
    # Only a symlink is resolved. Any other name, missing or not, is left as
    # it is, so the `..` removes it as text.
    #
    # @param dir [String] the absolute path the `..` comes after
    #
    # @return [String] the real target when `dir` is a symlink, otherwise `dir`
    #
    # @raise [SystemCallError] if `dir` is a symlink that cannot be followed
    #
    # @api private
    #
    def directory_to_leave(dir)
      File.symlink?(dir) ? real_directory(dir) : dir
    end
    private_class_method :directory_to_leave

    # Resolve a symlink to the directory it points at
    #
    # `File.realpath` raises for a dangling, looping, or unreachable link, but
    # returns normally for a link to a file, which a `..` cannot step out of,
    # and for a link to a directory the process may not search. The operating
    # system needs search permission on that directory to apply a `..` to it,
    # so `.` is looked up in it, which fails as the `..` would.
    #
    # @param link [String] the absolute path of a symlink, with no `..` in it
    #
    # @return [String] the real path of the directory the link points at
    #
    # @raise [SystemCallError] if the link cannot be followed, does not point at
    #   a directory, or points at a directory that cannot be searched
    #
    # @api private
    #
    def real_directory(link)
      File.realpath(link).tap do |real|
        raise Errno::ENOTDIR, link unless File.directory?(real)

        File.stat(File.join(real, '.'))
      end
    end
    private_class_method :real_directory
  end
end
