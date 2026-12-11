# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'

# Build a temporary directory tree in which a symlink points at a directory
# whose parent differs from the link's own parent
#
#     <tree_root>/a/link -> <tree_root>/a/real/nested
#
# The operating system follows `link` before it applies a `..`, so
# `a/link/../x` names `a/real/x`, where removing `link/..` as text gives `a/x`.
# `link_parent` is the directory the link's name is in and `real_parent` is the
# directory its target is in. `tree_root` is a real path, so paths built from
# it compare equal to the paths git and `File.realpath` report.
#
# Creating a symlink on Windows needs a privilege, and the operating system
# applies `..` as text there, so include this only in a group that does not run
# on Windows.
#
# @example
#   context 'when a .. comes directly after a symlink', unless: Gem.win_platform? do
#     include_context 'in a directory tree with a symlink'
#
#     it 'steps out of the target of the link' do
#       expect(File.realpath(File.join(link, '..'))).to eq(real_parent)
#     end
#   end
#
RSpec.shared_context 'in a directory tree with a symlink' do
  let(:tree_root) { File.realpath(Dir.mktmpdir('symlink-tree')) }
  let(:link_parent) { File.join(tree_root, 'a') }
  let(:real_parent) { File.join(link_parent, 'real') }
  let(:link) { File.join(link_parent, 'link') }

  before do
    FileUtils.mkdir_p(File.join(real_parent, 'nested'))
    File.symlink(File.join(real_parent, 'nested'), link)
  end

  after { FileUtils.rm_rf(tree_root) }
end
