# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'

# Create a directory that Windows also gives an 8.3 short name
#
# `long_path` and `short_path` name the same directory, and differ in their last two
# components. Use this only in examples that run on Windows.
#
# Whether a drive creates short names is a setting of the drive. The directory is made
# in the home directory because the temp directory on GitHub's Windows runners is on a
# drive that does not create them.
#
# Without short names, an example is skipped on a developer's machine and fails on CI,
# where a skip would go unnoticed.
#
RSpec.shared_context 'with a directory that has short names' do
  let(:short_names_root) { Dir.mktmpdir('short-names', Dir.home) }
  let(:long_path) { File.join(short_names_root, 'long-parent-name', 'long-child-name') }
  let(:short_path) { File.join(short_names_root, 'LONG-P~1', 'LONG-C~1') }

  before do
    FileUtils.mkdir_p(long_path)

    unless File.directory?(short_path)
      message = "Requires a drive that creates 8.3 short names, and the one with #{Dir.home} does not"
      raise message if ci_build?

      skip message
    end
  end

  after { FileUtils.rm_rf(short_names_root) }
end
