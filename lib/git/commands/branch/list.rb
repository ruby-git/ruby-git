# frozen_string_literal: true

require 'git/commands/base'

module Git
  module Commands
    module Branch
      # Implements the `git branch --list` command
      #
      # @example Basic branch listing
      #   list = Git::Commands::Branch::List.new(execution_context)
      #   branches = list.call
      #
      # @example List all branches (local and remote)
      #   list = Git::Commands::Branch::List.new(execution_context)
      #   all_branches = list.call(all: true)
      #
      # @example List branches containing a commit
      #   list = Git::Commands::Branch::List.new(execution_context)
      #   branches = list.call(contains: 'abc123')
      #
      # @example List branches with patterns
      #   list = Git::Commands::Branch::List.new(execution_context)
      #   feature_branches = list.call('feature/*')
      #
      # @note `arguments` block audited against https://git-scm.com/docs/git-branch/2.53.0
      #
      # @see Git::Commands::Branch
      #
      # @see https://git-scm.com/docs/git-branch git-branch
      #
      # @api private
      #
      class List < Git::Commands::Base
        # Options that take the next argument as their commit when given as a flag
        COMMIT_FILTERS = %i[merged no_merged contains no_contains].freeze
        private_constant :COMMIT_FILTERS

        arguments do
          literal 'branch'
          literal '--list'

          flag_or_value_option :color, inline: true, negatable: true
          flag_option %i[verbose v], max_times: 2
          flag_or_value_option :abbrev, inline: true, negatable: true
          flag_or_value_option :column, inline: true, negatable: true
          value_option :sort, inline: true, repeatable: true
          flag_or_value_option :merged
          flag_or_value_option :no_merged
          flag_or_value_option :contains
          flag_or_value_option :no_contains
          value_option :points_at
          value_option :format, inline: true
          flag_option %i[remotes r]
          flag_option %i[all a]
          flag_option %i[ignore_case i]
          flag_option :omit_empty

          end_of_options

          operand :pattern, repeatable: true
        end

        # @overload call(*pattern, **options)
        #
        #   Execute the `git branch --list` command
        #
        #   @param pattern [Array<String>] shell wildcard patterns to filter branches
        #
        #     If multiple patterns are given, a branch is shown if it matches any
        #     of the patterns
        #
        #   @param options [Hash] command options
        #
        #   @option options [Boolean, String, nil] :color (nil) color branches output
        #
        #     Pass `true` for `--color` or a string (`'always'`, `'never'`,
        #     `'auto'`) for `--color=<when>`
        #
        #   @option options [Boolean, nil] :no_color (nil) suppress colored output
        #     (`--no-color`)
        #
        #   @option options [Boolean, Integer, nil] :verbose (nil) show sha1 and
        #     commit subject for each branch
        #
        #     Pass `true` for `--verbose` (show sha1 and subject); pass `2` for
        #     `--verbose --verbose` (also show the linked worktree path and
        #     upstream branch name)
        #
        #     Alias: :v
        #
        #   @option options [Boolean, Integer, nil] :abbrev (nil) minimum sha1
        #     display length when used with verbose mode
        #
        #     Pass an integer for `--abbrev=<n>` or `true` for `--abbrev`
        #     (default length)
        #
        #   @option options [Boolean, nil] :no_abbrev (nil) show full sha1s
        #     (`--no-abbrev`)
        #
        #   @option options [Boolean, String, nil] :column (nil) display branch
        #     listing in columns
        #
        #     Pass `true` for `--column` or a string of options for
        #     `--column=<options>`
        #
        #     Only applicable in non-verbose mode
        #
        #   @option options [Boolean, nil] :no_column (nil) disable column output
        #     (`--no-column`)
        #
        #   @option options [String, Array<String>] :sort (nil) sort branches by
        #     the specified key(s)
        #
        #     Give an array to add multiple --sort options
        #     Prefix each key with '-' for descending order
        #     For example, sort: ['refname', '-committerdate']
        #
        #   @option options [Boolean, String, nil] :merged (nil) list only branches
        #     merged into the specified commit
        #
        #     Pass `true` to default to HEAD or a commit ref string to filter by
        #     that commit
        #
        #   @option options [Boolean, String, nil] :no_merged (nil) list only
        #     branches not merged into the specified commit
        #
        #     Pass `true` to default to HEAD or a commit ref string to filter by
        #     that commit
        #
        #   @option options [Boolean, String, nil] :contains (nil) list only
        #     branches that contain the specified commit
        #
        #     Pass `true` to default to HEAD or a commit ref string to filter by
        #     that commit
        #
        #   @option options [Boolean, String, nil] :no_contains (nil) list only
        #     branches that don't contain the specified commit
        #
        #     Pass `true` to default to HEAD or a commit ref string to filter by
        #     that commit
        #
        #   @option options [String] :points_at (nil) list only branches that
        #     point at the specified object
        #
        #   @option options [String] :format (nil) output format string for each
        #     branch
        #
        #   @option options [Boolean, nil] :remotes (nil) list only remote-tracking
        #     branches
        #
        #     Alias: :r
        #
        #   @option options [Boolean, nil] :all (nil) list both local and remote
        #     branches
        #
        #     Alias: :a
        #
        #   @option options [Boolean, nil] :ignore_case (nil) sort and filter
        #     branches case insensitively
        #
        #     Alias: :i
        #
        #   @option options [Boolean, nil] :omit_empty (nil) do not print a
        #     newline after formatted refs where the format expands to the empty
        #     string
        #
        #   @return [Git::CommandLine::Result] the result of calling `git branch --list`
        #
        #   @raise [ArgumentError] if unsupported options are provided
        #
        #   @raise [Git::FailedError] if git exits with a non-zero exit status
        #
        #   @api public
        #
        def call(*pattern, **)
          return super if pattern.empty?

          super(*pattern, **with_explicit_head({ ** }))
        end

        private

        # Spells out the `HEAD` default of each commit filter given as `true`
        #
        # Git reads the argument after a bare filter flag as its commit. With
        # patterns, that argument is the `--` in front of them, which would leave
        # the patterns without a separator.
        #
        # @param given [Hash] the options passed to {#call}
        #
        # @return [Hash] the options with `'HEAD'` for each filter that is `true`
        #
        def with_explicit_head(given)
          given.to_h { |name, value| [name, value == true && COMMIT_FILTERS.include?(name) ? 'HEAD' : value] }
        end
      end
    end
  end
end
