# frozen_string_literal: true

require 'git/commands/base'

module Git
  module Commands
    module Remote
      # `git remote add` command
      #
      # Adds a new remote to the repository, associating a name with a URL and
      # configuring how tracking branches and tags are handled.
      #
      # @example Add a remote with a name and URL
      #   add = Git::Commands::Remote::Add.new(execution_context)
      #   add.call('origin', 'https://example.com/repo.git')
      #
      # @example Add a remote and immediately fetch
      #   add = Git::Commands::Remote::Add.new(execution_context)
      #   add.call('upstream', 'https://example.com/upstream.git', fetch: true)
      #
      # @example Track a specific branch and disable tag import
      #   add = Git::Commands::Remote::Add.new(execution_context)
      #   add.call('origin', 'https://example.com/repo.git', track: 'main', no_tags: true)
      #
      # @note `arguments` block audited against https://git-scm.com/docs/git-remote/2.53.0
      #
      # @see Git::Commands::Remote
      #
      # @see https://git-scm.com/docs/git-remote git-remote
      #
      # @api private
      #
      class Add < Git::Commands::Base
        arguments do
          literal 'remote'
          literal 'add'
          value_option %i[track t], repeatable: true
          value_option %i[master m]
          flag_option %i[fetch f]
          flag_option :tags, negatable: true
          value_option :mirror, inline: true
          execution_option :chdir

          end_of_options

          # With --fetch, git remote add hands the name to an internal git fetch
          # with no '--' before it, so a name that starts with '-' would be read as
          # a fetch option despite the '--' emitted here. The name is rejected
          # without --fetch as well: git pull and git remote update misread such a
          # remote name in the same way.
          operand :name, required: true, reject_option_like: true
          operand :url, required: true
        end

        # @!method call(*, **options)
        #
        #   @param options [Hash] command options
        #
        #   @option options [String, Array<String>] :track (nil) command option key; see
        #     overload docs for the full option list
        #
        #   @overload call(name, url, **options)
        #
        #     Execute the `git remote add` command
        #
        #     @param name [String] the remote name to create
        #
        #       A name that starts with `-` is rejected.
        #
        #     @param url [String] the remote URL to configure
        #
        #     @param options [Hash] command options
        #
        #     @option options [String, Array<String>] :track (nil) track only the given branch(es) during fetch
        #
        #       Accepts a single branch name or an array; each value causes a separate `--track` flag.
        #
        #       Alias: :t
        #
        #     @option options [String] :master (nil) set the remote HEAD symbolic ref to the given branch
        #
        #       Alias: :m
        #
        #     @option options [Boolean, nil] :fetch (nil) fetch the remote immediately after adding it
        #
        #       Alias: :f
        #
        #     @option options [Boolean, nil] :tags (nil) import all tags from the remote (`--tags`)
        #
        #     @option options [Boolean, nil] :no_tags (nil) disable importing tags from the remote (`--no-tags`)
        #
        #     @option options [String] :mirror (nil) set mirror mode
        #
        #       Common values are `'fetch'` and `'push'`.
        #
        #     @return [Git::CommandLine::Result] the result of calling `git remote add`
        #
        #     @raise [ArgumentError] if unsupported options are provided
        #
        #     @raise [ArgumentError] if `name` starts with `-`
        #
        #       With `--fetch`, `git remote add` hands the name to an internal
        #       `git fetch` with no `--` before it, so git would read such a name as a
        #       fetch option.
        #
        #     @raise [Git::FailedError] if git exits with a non-zero exit status
      end
    end
  end
end
