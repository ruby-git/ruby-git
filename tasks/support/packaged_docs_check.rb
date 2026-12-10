# frozen_string_literal: true

require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'

# Checks that a gem's documentation builds from its built package, not only from the
# source checkout
#
# A documentation host such as rubydoc.info builds a gem's docs from the published
# gem: it unpacks the gem and runs YARD there, with the .yardopts the gem contains.
# This check does the same with a built gem. A file that .yardopts names and the
# package leaves out makes it fail, as does any other YARD warning.
module PackagedDocsCheck
  # Raised when YARD fails or prints a warning
  class Failed < StandardError; end

  module_function

  # Unpack the gem and build its YARD docs from the unpacked files
  #
  # YARD is the one in the calling project's bundle, with that bundle's markup
  # gems, so this must run where the bundle is set up, as under `bundle exec`. It
  # runs in safe mode, as a documentation host runs it, and with warnings treated as
  # failures: YARD only warns about an extra file it cannot find, and exits 0. The
  # generated docs go to a temporary directory and are removed.
  #
  # @param gem_file [String] the built gem to check
  # @param out [Symbol, String, IO, Array] where YARD writes standard output, as a
  #   Process.spawn redirect target; by default, this process's standard output
  # @param err [Symbol, String, IO, Array] where YARD writes standard error, as a
  #   Process.spawn redirect target; by default, this process's standard error
  # @return [true] when the docs build without a warning
  # @raise [Failed] if YARD fails or prints a warning
  def run(gem_file, out: :out, err: :err)
    Dir.mktmpdir('packaged-docs-check') do |tmp_dir|
      unpacked_dir = File.join(tmp_dir, 'gem')
      Gem::Package.new(File.expand_path(gem_file)).extract_files(unpacked_dir)

      arguments = ['--output-dir', File.join(tmp_dir, 'doc'), '--db', File.join(tmp_dir, 'yardoc')]
      next true if system(*yard_doc_command, *arguments, chdir: unpacked_dir, out: out, err: err, exception: false)

      raise Failed, 'yard doc failed or printed a warning for the unpacked gem; see its output above'
    end
  end

  # Run the bundle's yard in the running Ruby the way its yard script does. `ruby -S
  # yard` would search PATH, where a version manager's shim (asdf, rbenv) may be a
  # shell script or belong to a different Ruby.
  def yard_doc_command
    [RbConfig.ruby, '-e', 'load Gem.bin_path("yard", "yard")', '--', 'doc', '--fail-on-warning', '--safe']
  end
  private_class_method :yard_doc_command
end
