# frozen_string_literal: true

require 'spec_helper'
require 'git/url'

RSpec.describe Git::URL, :integration do
  include Git::IntegrationTestHelpers

  describe '.clone_to' do
    let(:tmp_dir) { Dir.mktmpdir }
    let(:source_url) { File.join(tmp_dir, 'server', 'my_project') }

    before do
      repo = init_test_repo(source_url)
      repo.commit('Initial commit', allow_empty: true)
    end

    after { FileUtils.remove_entry(tmp_dir) }

    # Run real git directly to compare its default destination with clone_to's prediction.
    context 'when cloning a working repository' do
      it 'predicts the directory git creates' do
        predicted = described_class.clone_to(source_url)
        system(Git.config.binary_path, 'clone', '--quiet', source_url, chdir: tmp_dir, exception: true)
        expect(File).to be_directory(File.join(tmp_dir, predicted))
      end
    end

    context 'when cloning a bare repository' do
      it 'predicts the directory git creates' do
        predicted = described_class.clone_to(source_url, bare: true)
        system(Git.config.binary_path, 'clone', '--quiet', '--bare', source_url, chdir: tmp_dir, exception: true)
        expect(File).to be_directory(File.join(tmp_dir, predicted))
      end
    end

    context 'when cloning a mirror repository' do
      it 'predicts the directory git creates' do
        predicted = described_class.clone_to(source_url, mirror: true)
        system(Git.config.binary_path, 'clone', '--quiet', '--mirror', source_url, chdir: tmp_dir, exception: true)
        expect(File).to be_directory(File.join(tmp_dir, predicted))
      end
    end
  end
end
