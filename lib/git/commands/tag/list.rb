# frozen_string_literal: true

require 'git/commands/base'

module Git
  module Commands
    module Tag
      # Implements the `git tag --list` command
      #
      # This command lists existing tags with optional filtering and sorting.
      #
      # @example Basic tag listing
      #   list = Git::Commands::Tag::List.new(execution_context)
      #   tags = list.call
      #
      # @example List tags matching a pattern
      #   list = Git::Commands::Tag::List.new(execution_context)
      #   tags = list.call('v1.*')
      #
      # @example List tags containing a commit
      #   list = Git::Commands::Tag::List.new(execution_context)
      #   tags = list.call(contains: 'abc123')
      #
      # @example List tags with multiple patterns
      #   list = Git::Commands::Tag::List.new(execution_context)
      #   tags = list.call('v1.*', 'v2.*', sort: 'version:refname')
      #
      # @note `arguments` block audited against https://git-scm.com/docs/git-tag/2.53.0
      #
      # @see Git::Commands::Tag
      #
      # @see https://git-scm.com/docs/git-tag git-tag
      #
      # @api private
      #
      class List < Git::Commands::Base
        # Options that take the next argument as their commit when given as a flag
        COMMIT_FILTERS = %i[contains no_contains merged no_merged points_at].freeze
        private_constant :COMMIT_FILTERS

        arguments do
          literal 'tag'
          literal '--list'

          # Annotation display
          flag_or_value_option :n, inline: true

          # Output ordering and presentation
          value_option :sort, inline: true, repeatable: true
          flag_or_value_option :color, inline: true
          flag_option %i[ignore_case i]
          flag_option :omit_empty
          flag_or_value_option :column, negatable: true, inline: true

          # Filtering
          flag_or_value_option :contains
          flag_or_value_option :no_contains
          flag_or_value_option :merged
          flag_or_value_option :no_merged
          flag_or_value_option :points_at

          # Output format
          value_option :format, inline: true

          end_of_options
          operand :pattern, repeatable: true
        end

        # @overload call(*pattern, **options)
        #
        #   Execute the `git tag --list` command
        #
        #   @param pattern [Array<String>] shell wildcard patterns to filter tags
        #
        #     Multiple patterns can be provided; a tag is shown if it matches any pattern.
        #
        #   @param options [Hash] command options
        #
        #   @option options [Boolean, Integer, nil] :n (nil) number of annotation lines to print
        #
        #     Pass `true` to print the first annotation line, or an integer to print that
        #     many lines. If the tag is not annotated, the commit message is displayed instead.
        #
        #   @option options [String, Array<String>] :sort (nil) sort tags by the specified
        #     key(s)
        #
        #     Prefix `-` to sort in descending order. Common keys: 'refname',
        #     '-refname', 'creatordate', '-creatordate', and 'version:refname'.
        #
        #   @option options [Boolean, String, nil] :color (nil) colorize output per colors
        #     specified in `--format`
        #
        #     Pass `true` for `--color`, or one of `'always'`, `'never'`, `'auto'`.
        #
        #   @option options [Boolean, nil] :ignore_case (nil) sort and filter tags without
        #     case sensitivity
        #
        #     Alias: :i
        #
        #   @option options [Boolean, nil] :omit_empty (nil) skip trailing newlines for
        #     refs whose formatted output is empty
        #
        #   @option options [Boolean, String, nil] :column (nil) display tag listing in
        #     columns
        #
        #     Pass `true` for `--column` or a comma-separated options string for
        #     `--column=<options>`.
        #
        #   @option options [Boolean, nil] :no_column (nil) disable column output
        #     (`--no-column`)
        #
        #   @option options [Boolean, String, nil] :contains (nil) list only tags that
        #     contain the specified commit
        #
        #     Pass `true` to use HEAD, or a commit reference string.
        #
        #   @option options [Boolean, String, nil] :no_contains (nil) list only tags that do
        #     not contain the specified commit
        #
        #     Pass `true` to use HEAD, or a commit reference string.
        #
        #   @option options [Boolean, String, nil] :merged (nil) list only tags whose commits
        #     are reachable from the specified commit
        #
        #     Pass `true` to use HEAD, or a commit reference string.
        #
        #   @option options [Boolean, String, nil] :no_merged (nil) list only tags whose
        #     commits are not reachable from the specified commit
        #
        #     Pass `true` to use HEAD, or a commit reference string.
        #
        #   @option options [Boolean, String, nil] :points_at (nil) list only tags that point
        #     at the specified object
        #
        #     Pass `true` to use HEAD, or an object reference string.
        #
        #   @option options [String] :format (nil) output format string for each tag
        #
        #   @return [Git::CommandLine::Result] the result of calling `git tag --list`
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
