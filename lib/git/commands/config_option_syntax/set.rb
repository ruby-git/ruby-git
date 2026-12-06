# frozen_string_literal: true

require 'git/commands/base'

module Git
  module Commands
    module ConfigOptionSyntax
      # Set a config value
      #
      # Wraps the implicit `git config <name> <value>` set mode to assign
      # a value to a config key, optionally replacing only the entry
      # matching a value regex.
      #
      # @example Set a local config value
      #   cmd = Git::Commands::ConfigOptionSyntax::Set.new(lib)
      #   cmd.call('user.name', 'Alice')
      #
      # @example Set a global config value
      #   cmd = Git::Commands::ConfigOptionSyntax::Set.new(lib)
      #   cmd.call('user.name', 'Alice', global: true)
      #
      # @example Set a value with a type constraint
      #   cmd = Git::Commands::ConfigOptionSyntax::Set.new(lib)
      #   cmd.call('core.bare', 'true', type: 'bool')
      #
      # @note `arguments` block audited against https://git-scm.com/docs/git-config/2.53.0
      #
      # @see Git::Commands::ConfigOptionSyntax
      #
      # @see https://git-scm.com/docs/git-config git-config documentation
      #
      # @api private
      #
      class Set < Git::Commands::Base
        arguments do
          literal 'config'

          # Write modifiers
          flag_option :replace_all
          flag_option :append
          value_option :comment

          # File-scope options
          flag_option :global
          flag_option :system
          flag_option :local
          flag_option :worktree
          value_option %i[file f]
          value_option :blob

          # Value matching
          flag_option :fixed_value

          # Type constraint
          value_option :type, inline: true
          flag_option :no_type

          # Operands
          end_of_options

          # git config with no action option parses its arguments a second time,
          # after the '--' is gone, so a name that starts with '-' would be read as
          # an option (--unset, --remove-section and the rest) despite the '--'
          # emitted here. The value is not affected.
          operand :name, required: true, reject_option_like: true
          operand :value, required: true
          operand :value_regex
        end

        # @!method call(*, **options)
        #
        #   @param options [Hash] command options
        #
        #   @option options [Boolean, nil] :replace_all (nil) command option key;
        #     see overload docs for the full option list
        #
        #   @overload call(name, value, value_regex = nil, **options)
        #
        #     Execute the `git config <name> <value>` command
        #
        #     @param name [String] the config key name to set
        #
        #       A name that starts with `-` is rejected.
        #
        #     @param value [String] the value to assign
        #
        #     @param value_regex [String, nil] (nil) optional regex to match the existing value to replace
        #
        #     @param options [Hash] command options
        #
        #     @option options [Boolean, nil] :replace_all (nil) replace all lines matching the key
        #
        #     @option options [Boolean, nil] :append (nil) add a new line without altering existing values
        #
        #     @option options [String] :comment (nil) append a comment at the end of new or modified lines
        #
        #     @option options [Boolean, nil] :global (nil) write to global config (`~/.gitconfig`)
        #
        #     @option options [Boolean, nil] :system (nil) write to system config
        #
        #     @option options [Boolean, nil] :local (nil) write to repository config (`.git/config`)
        #
        #     @option options [Boolean, nil] :worktree (nil) write to worktree config
        #
        #     @option options [String] :file (nil) write to the specified file
        #
        #       Alias: :f
        #
        #     @option options [String] :blob (nil) read from the specified blob
        #
        #     @option options [Boolean, nil] :fixed_value (nil) treat the value regex as an exact string
        #
        #     @option options [String] :type (nil) ensure the value conforms to the given type
        #
        #     @option options [Boolean, nil] :no_type (nil) unset the previously set type specifier;
        #       `true` emits `--no-type`
        #
        #     @return [Git::CommandLine::Result] the result of calling `git config`
        #
        #     @raise [ArgumentError] if unsupported options are provided
        #
        #     @raise [ArgumentError] if `name` starts with `-`
        #
        #       `git config` with no action option parses its arguments a second
        #       time, after the `--` is gone, so git would read such a name as an
        #       option.
        #
        #     @raise [Git::FailedError] if git exits with a non-zero exit status
      end
    end
  end
end
