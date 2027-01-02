# frozen_string_literal: true

module Git
  # Represents the result of running `git fsck`
  #
  # This class provides structured access to the objects found during a
  # repository integrity check, categorized by their status, along with the exit
  # status and stderr of the run.
  #
  # git reports some findings, such as a branch that points at a tag, only in the
  # exit status and stderr. A result for such a run has no flagged objects, but
  # {#any_issues?} still returns true.
  #
  # A warning about a ref, as opposed to an object, appears only in {#stderr}. It
  # flags no object and git exits 0, so {#any_issues?} returns false.
  #
  # @api public
  #
  class FsckResult
    # Objects not referenced by any other object
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :dangling

    # Objects that are referenced but not present in the repository
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :missing

    # Objects not reachable from any ref
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :unreachable

    # Objects with warnings (each includes a message)
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :warnings

    # Objects that failed a check (each includes a message)
    #
    # An object git cannot read gets no `error in` line, so it is not listed here
    # and appears only in {#stderr}.
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :errors

    # Root nodes (commits with no parents) when --root is used
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :root

    # Tagged objects when --tags is used
    #
    # @return [Array<Git::FsckObject>]
    attr_reader :tagged

    # The exit status of `git fsck`
    #
    # git sets a bit in this status for each kind of problem it finds. A nonzero
    # status can also mean the run failed for a reason unrelated to the repository,
    # such as an object name git rejects or a wrapper set as `binary_path` that
    # never ran git. {#stderr} says which.
    #
    # @return [Integer]
    attr_reader :exit_status

    # What `git fsck` wrote to stderr
    #
    # For a finding that is not on an object list, this is where git names the ref,
    # object, or file that failed.
    #
    # @return [String]
    attr_reader :stderr

    # rubocop:disable Metrics/ParameterLists

    # Create a new FsckResult
    #
    # @param dangling [Array<Git::FsckObject>] dangling objects
    #
    # @param missing [Array<Git::FsckObject>] missing objects
    #
    # @param unreachable [Array<Git::FsckObject>] unreachable objects
    #
    # @param warnings [Array<Git::FsckObject>] objects with warnings
    #
    # @param errors [Array<Git::FsckObject>] objects that failed a check
    #
    # @param root [Array<Git::FsckObject>] root nodes
    #
    # @param tagged [Array<Git::FsckObject>] tagged objects
    #
    # @param exit_status [Integer] the exit status of `git fsck`
    #
    # @param stderr [String] what `git fsck` wrote to stderr
    #
    def initialize(
      dangling: [], missing: [], unreachable: [], warnings: [], errors: [], root: [], tagged: [], exit_status: 0,
      stderr: ''
    )
      @dangling = dangling
      @missing = missing
      @unreachable = unreachable
      @warnings = warnings
      @errors = errors
      @root = root
      @tagged = tagged
      @exit_status = exit_status
      @stderr = stderr
    end

    # rubocop:enable Metrics/ParameterLists

    # Returns true if any issues were found
    #
    # An issue is a flagged object or a nonzero {#exit_status}. A nonzero status
    # does not always mean the repository is damaged. See {#exit_status}.
    #
    # @example Check for repository issues
    #   result = git.fsck
    #   puts "Repository has issues!" if result.any_issues?
    #
    # @return [Boolean]
    #
    def any_issues?
      !exit_status.zero? || [dangling, missing, unreachable, warnings, errors].any?(&:any?)
    end

    # Returns true if no issues were found
    #
    # Returns false for a nonzero {#exit_status}, even with no flagged objects. A
    # warning about a ref does not make this false. See {Git::FsckResult}.
    #
    # @example Check if the result is empty
    #   result = git.fsck
    #   puts "Repository is clean" if result.empty?
    #
    # @return [Boolean]
    #
    def empty?
      !any_issues?
    end

    # Returns all objects from all categories (excluding informational root/tagged)
    #
    # @example Iterate over all objects
    #   result = git.fsck
    #   result.all_objects.each { |obj| puts obj.oid }
    #
    # @return [Array<Git::FsckObject>]
    #
    def all_objects
      dangling + missing + unreachable + warnings + errors
    end

    # Returns the total number of flagged objects
    #
    # An object flagged for more than one reason counts once for each. A finding git
    # reports only in {#exit_status} and {#stderr} is not counted, so this can be 0
    # when {#any_issues?} is true.
    #
    # @example Count flagged objects
    #   result = git.fsck
    #   puts "Found #{result.count} flagged objects"
    #
    # @return [Integer]
    #
    def count
      all_objects.size
    end

    # Returns a hash of the object lists
    #
    # The hash leaves out {#exit_status} and {#stderr}, so a run with findings git
    # reports only in those has the same hash as a clean run. Use {#any_issues?} to
    # check for problems.
    #
    # Every call warns through {Git::Deprecation}.
    #
    # @example Convert to a hash
    #   result = git.fsck
    #   result.to_h # => { dangling: [...], missing: [...], ... }
    #
    # @example Read an object list instead
    #   result = git.fsck
    #   result.dangling # => [...]
    #
    # @return [Hash{Symbol => Array<Git::FsckObject>}]
    #
    # @deprecated Use the result readers, such as {#dangling} and {#missing}, instead.
    #   Will be removed in v7.0.0.
    #
    def to_h
      Git::Deprecation.warn(
        'Git::FsckResult#to_h is deprecated and will be removed in v7.0.0. ' \
        'Use the result readers, such as #dangling and #missing, instead.'
      )
      {
        dangling: dangling, missing: missing, unreachable: unreachable,
        warnings: warnings, errors: errors, root: root, tagged: tagged
      }
    end
  end
end
