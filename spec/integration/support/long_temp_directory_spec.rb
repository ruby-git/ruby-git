# frozen_string_literal: true

require 'spec_helper'

# The short names come from the filesystem, so the expansion is tested against real
# directories. `spec_helper` loads the module from `spec/support`.

RSpec.describe LongTempDirectory, :integration do
  describe '.expand' do
    subject(:expanded) { described_class.expand(path) }

    context 'when the platform is not Windows', skip: Gem.win_platform? && 'Checks the other platforms' do
      let(:path) { '/tmp/LONGNA~1/../x' }

      it 'returns the path unchanged' do
        expect(expanded).to eq(path)
      end
    end

    context 'when the platform is Windows', skip: unless_windows('An 8.3 short name') do
      context 'with a UNC path' do
        let(:path) { '//server/share/LONGNA~1' }

        it 'returns the path unchanged' do
          expect(expanded).to eq(path)
        end
      end

      context 'with short names in more than one component' do
        include_context 'with a directory that has short names'

        let(:path) { short_path }

        it 'expands every component' do
          expect(expanded).to eq(long_path)
        end
      end

      context 'with a directory named ~' do
        include_context 'with a directory that has short names'

        let(:path) { File.join(short_path, '~', 'child') }

        before { FileUtils.mkdir_p(path) }

        it 'keeps the ~ instead of expanding it to the home directory' do
          expect(expanded).to eq(File.join(long_path, '~', 'child'))
        end
      end
    end
  end

  describe '.apply' do
    subject(:apply) { described_class.apply(tmpdir:, env:) }

    let(:env) { { 'TEMP' => tmpdir } }

    context 'when the temp directory has no short names' do
      let(:tmpdir) { Dir.tmpdir }

      it 'leaves the environment unchanged' do
        expect { apply }.not_to(change { env })
      end
    end

    context 'when the temp directory has short names', skip: unless_windows('An 8.3 short name') do
      include_context 'with a directory that has short names'

      let(:tmpdir) { short_path }

      it 'sets TMPDIR to the long path' do
        apply

        expect(env).to eq('TEMP' => short_path, 'TMPDIR' => long_path)
      end
    end
  end
end
