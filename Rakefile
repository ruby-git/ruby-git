# frozen_string_literal: true

require 'rake/clean'

# Load all .rake files from tasks and its subdirectories.
Dir.glob('tasks/**/*.rake').each { |r| load r }

default_tasks = %i[spec:unit spec:integration rubocop markdown:links]
default_tasks << :yard if Rake::Task.task_defined?(:yard)
default_tasks << :build
# tasks/test_gem.rake defines test:gem_docs only where the docs toolchain is installed
default_tasks << 'test:gem_docs' if Rake::Task.task_defined?('test:gem_docs')

desc 'Run all CI tasks (tests, linters, yard, build, and the docs build from the gem)'
task default: default_tasks

module Rake
  # Overload Rake::Task to add logging
  class Task
    # Store the original execute method
    alias original_execute execute

    # Override execute to add a print statement
    def execute(args = nil)
      # Only output the task name if it wasn't the only top-level task
      # rake default      # => output task name for each task called by the default task
      # rake rubocop      # => do not output the task name
      # rake rubocop yard # => output task name for rubocop and yard
      top_level_tasks = Rake.application.top_level_tasks
      box("rake #{name}") unless top_level_tasks.length == 1 && name == top_level_tasks[0]
      original_execute(args)
    end

    private

    def box(message)
      width = message.length + 2
      puts "┌#{'─' * width}┐"
      puts "│ #{message} │"
      puts "└#{'─' * width}┘"
    end
  end
end
