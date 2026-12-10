# frozen_string_literal: true

require_relative 'support/installed_gem_check'

desc 'Build the git gem, install it into an empty gem home, and run a sanity check'
task 'test:gem' do
  output = InstalledGemCheck.run('git.gemspec', <<~RUBY)
    require 'git'
    puts Git.open('.').log.execute.size
  RUBY
  raise "Expected gem test to return an integer, got: #{output.inspect}" unless output.chomp.match?(/\A\d+\z/)

  puts 'Gem Test Succeeded'
end

# Documentation hosts build on MRI, and the docs toolchain is not a development
# dependency on JRuby or TruffleRuby (see tasks/yard.rake).
unless RUBY_PLATFORM == 'java' || RUBY_ENGINE == 'truffleruby'
  require_relative 'support/packaged_docs_check'

  desc 'Build the YARD docs from the built gem, as rubydoc.info does'
  task 'test:gem_docs' => :build do
    PackagedDocsCheck.run(File.join('pkg', "#{Bundler::GemHelper.gemspec.full_name}.gem"))

    puts 'Gem Docs Test Succeeded'
  end
end
