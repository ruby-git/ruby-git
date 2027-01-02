# frozen_string_literal: true

module Git
  module Parsers
    # Parser for `git grep` output
    #
    # Provides a class method that transforms raw `git grep --null` output into a
    # structured Hash consumed by the `Git::Repository::ObjectOperations` facade.
    #
    # This parser is a pure text transformer with no exit-status logic. The
    # calling facade is responsible for interpreting the command's exit status
    # before delegating output parsing to this class.
    #
    # @api private
    #
    module Grep
      module_function

      # Parse `git grep --line-number --null --no-color` output into a match hash
      #
      # With `--null`, git separates the path and line number fields with NUL
      # bytes: `treeish:filename\0linenum\0text\n`. This keeps filenames that
      # contain newlines or `:<digits>:` from being split at those characters.
      #
      # @param output [String] raw output from `git grep --null --line-number`
      #
      # @return [Hash<String, Array<Array(Integer, String)>>] hash mapping
      #   `"treeish:filename"` keys to arrays of `[line_number, text]` pairs
      #
      # @api private
      #
      def parse(output)
        matches = Hash.new { |h, k| h[k] = [] }
        output.scan(/([^\0]+)\0(\d+)\0([^\n]*)(?:\n|\z)/) do |filename, line_num, text|
          matches[filename] << [line_num.to_i, text.delete_suffix("\r")]
        end
        matches
      end
    end
  end
end
