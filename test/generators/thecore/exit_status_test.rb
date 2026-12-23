# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'tmpdir'
require 'generators/thecore/model/model_generator'
require 'generators/thecore/migration/migration_generator'
require 'generators/thecore/root_action/root_action_generator'
require 'generators/thecore/member_action/member_action_generator'
require 'generators/thecore/collection_action/collection_action_generator'
require 'generators/thecore/atom/atom_generator'
require 'support/exit_status'

# Guard errors of every thecore generator, as `bin/rails generate` runs them (#32).
module Thecore
  module Generators
    class ExitStatusTest < ActiveSupport::TestCase
      include ExitStatus

      setup do
        # A host app of a Thecore Workspace (<ws>/apps/host) and an ATOM folder with no gemspec.
        @ws = Dir.mktmpdir('thecore_generators_exit_status')
        @root = File.join(@ws, 'apps', 'host')
        FileUtils.mkdir_p(@root)
        FileUtils.mkdir_p(File.join(@ws, 'atoms', 'nogem'))
      end

      teardown { FileUtils.rm_rf(@ws) }

      def written_files
        Dir.glob('**/*', File::FNM_DOTMATCH, base: @ws).reject { |f| File.directory?(File.join(@ws, f)) }
      end

      test 'GEN-009 --atom naming a directory without a gemspec prints the error, writes nothing and exits 1' do
        [Thecore::Generators::ModelGenerator, Thecore::Generators::MigrationGenerator].each do |klass|
          status, stderr = start_and_capture_exit(klass, ['Thing2', '--atom=nogem'], destination_root: @root)

          assert_equal 1, status, klass.name
          assert_includes stderr, "No ATOM named 'nogem' found at #{@ws}/atoms/nogem " \
                                  '(expected a nogem.gemspec or nogem.gemspec inside it).'
          assert_empty written_files, klass.name
        end
      end

      test 'GEN-009 a working directory in an ATOM without a gemspec prints the error, writes nothing, exits 1' do
        status, stderr = Dir.chdir(File.join(@ws, 'atoms', 'nogem')) do
          start_and_capture_exit(Thecore::Generators::ModelGenerator, ['Thing2'], destination_root: @root)
        end

        assert_equal 1, status
        assert_includes stderr,
                        "#{@ws}/atoms/nogem is under the Workspace's atoms/ but has no gemspec - " \
                        'not a valid Thecore ATOM.'
        assert_empty written_files
      end

      test "GEN-027 an invalid action name prints the kind's message, writes nothing and exits 1" do
        {
          Thecore::Generators::RootActionGenerator => 'root action',
          Thecore::Generators::MemberActionGenerator => 'member action',
          Thecore::Generators::CollectionActionGenerator => 'collection action'
        }.each do |klass, kind|
          %w[9x CamelName ns/thing Bad-Name].each do |name|
            status, stderr = start_and_capture_exit(klass, [name], destination_root: @root)

            assert_equal 1, status, "#{kind} #{name}"
            assert_match(/'#{Regexp.escape(name)}' is not a valid #{kind} name - use snake_case, starting with/,
                         stderr)
            assert_empty written_files, "#{kind} #{name}"
          end
        end
      end

      test 'GEN-036 a thecore:atom guard prints its message, writes nothing and exits 1' do
        status, stderr = start_and_capture_exit(Thecore::Generators::AtomGenerator, ['bad name', '--non-interactive'],
                                                destination_root: @root)

        assert_equal 1, status
        assert_includes stderr, "'bad name' is not a valid ATOM name"

        status, stderr = start_and_capture_exit(Thecore::Generators::AtomGenerator, ['probe_atom', '--non-interactive'],
                                                destination_root: @root)

        assert_equal 1, status
        assert_includes stderr,
                        'Missing required flags for --non-interactive: ' \
                        '--summary, --description, --author, --email, --url, --forge'
        assert_empty written_files
      end
    end
  end
end
