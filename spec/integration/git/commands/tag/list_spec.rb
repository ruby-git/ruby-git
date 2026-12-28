# frozen_string_literal: true

require 'spec_helper'
require 'git/commands/tag/list'

RSpec.describe Git::Commands::Tag::List, :integration do
  include_context 'in an empty repository'

  subject(:command) { described_class.new(execution_context) }

  describe '#call' do
    describe 'when the command succeeds' do
      it 'returns a Git::CommandLine::Result with output' do
        write_file('file.txt', 'content')
        repo.add('file.txt')
        repo.commit('Initial commit')
        repo.tag_create('v1.0.0')

        result = command.call

        expect(result).to be_a(Git::CommandLine::Result)
        expect(result.stdout).not_to be_empty
      end

      it 'uses HEAD for a commit filter given as true with a pattern' do
        write_file('file.txt')
        repo.add('file.txt')
        repo.commit('Initial commit')
        repo.tag_create('v1.0.0')

        result = command.call('v1.0.0', contains: true, format: '%(refname:short)')

        expect(result.stdout).to eq('v1.0.0')
      end

      it 'does not pass a pattern as an option when a tag is named --' do
        write_file('file.txt')
        repo.add('file.txt')
        repo.commit('Initial commit')
        execution_context.command_capturing('update-ref', 'refs/tags/--', 'HEAD')

        result = command.call('--format=INJECTED', contains: true)

        expect(result.stdout).to be_empty
      end
    end

    describe 'when the command fails' do
      it 'raises FailedError for invalid options' do
        expect { command.call(contains: 'nonexistent-ref') }.to raise_error(Git::FailedError)
      end
    end
  end
end
