# frozen_string_literal: true

require 'tmpdir'

# Gives the specs a temp directory whose path has no Windows 8.3 short names
#
# Windows can set `TEMP` to a path such as `C:\Users\LONGNA~1\AppData\Local\Temp`. Git
# reports the long form of a path, but on MRI `File.realpath` keeps the short names, so
# a spec that compares the two fails although both name the same directory.
#
# `spec_helper` calls {.apply} before any spec creates a temp directory.
#
module LongTempDirectory
  # Point `TMPDIR` at the long form of the temp directory, if that differs
  #
  # `Dir.tmpdir` reads `TMPDIR` before `TMP` and `TEMP`, so every later
  # `Dir.mktmpdir` and `Tempfile` uses the long form.
  #
  # @param tmpdir [String] the current temp directory
  #
  # @param env [ENV, Hash] the environment to change
  #
  # @return [void]
  #
  def self.apply(tmpdir: Dir.tmpdir, env: ENV)
    long = expand(tmpdir)
    env['TMPDIR'] = long unless long == tmpdir
  end

  # Expand the 8.3 short names in a path
  #
  # @param path [String] the absolute path of an existing directory
  #
  # @return [String] the long form of the path, or the path unchanged if it does not
  #   start with a drive letter or the platform is not Windows
  #
  def self.expand(path)
    return path unless Gem.win_platform? && path.match?(/\A[a-z]:/i)

    # JRuby's File.expand_path keeps short names, and its File.realpath expands them.
    # MRI is the other way round, and File.expand_path expands only the last component,
    # so each component is expanded in turn. It is joined to its parent first, because
    # File.expand_path reads a leading ~ in its first argument as a home directory.
    return File.realpath(path) if RUBY_ENGINE == 'jruby'

    drive, *names = File.expand_path(path).split('/')
    names.inject("#{drive}/") { |parent, name| File.expand_path(File.join(parent, name)) }
  end
end
