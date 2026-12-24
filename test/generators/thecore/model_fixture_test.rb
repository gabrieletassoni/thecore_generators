# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'
require 'active_support/testing/stream'
require 'generators/thecore/model/model_generator'
require 'support/redirected_db_migrate_path'

# The fixture of a model that references a record no fixture of the app defines (GEN-085), loaded into
# PostgreSQL with its foreign key, as `fixtures :all` does.
module Thecore
  module Generators
    class ModelFixtureTest < ActiveSupport::TestCase
      include ActiveSupport::Testing::Stream
      include RedirectedDbMigratePath

      attr_reader :destination_root

      setup(prepend: true) { @destination_root = Dir.mktmpdir('thecore_generators_fixture') }
      teardown do
        ActiveRecord::FixtureSet.reset_cache
        FileUtils.rm_rf(@destination_root)
      end

      def fixture_path(name)
        File.join(destination_root, 'test/fixtures', "#{name}.yml")
      end

      def write_fixture(name, content)
        FileUtils.mkdir_p(File.dirname(fixture_path(name)))
        File.write(fixture_path(name), content)
      end

      def generate(*args)
        capture(:stdout) { ModelGenerator.start([*args, '--non-interactive'], destination_root: destination_root) }
        File.read(fixture_path(args.first.underscore.pluralize))
      end

      # The suite's transaction drops the tables.
      def create_tables(connection)
        connection.create_table(:vehicles) { |t| t.string :plate, null: false }
        connection.create_table(:stops) do |t|
          t.references :vehicle, null: false, foreign_key: true
          t.string :name
        end
      end

      # The number of stops loaded.
      def insert_fixtures(*names)
        connection = ActiveRecord::Base.connection
        create_tables(connection)
        directory = File.join(destination_root, 'test/fixtures')
        stub_const(Object, :Vehicle, Class.new(ApplicationRecord), exists: false) do
          stub_const(Object, :Stop, Class.new(ApplicationRecord) { belongs_to :vehicle }, exists: false) do
            ActiveRecord::FixtureSet.create_fixtures(directory, names)
          end
        end
        connection.check_all_foreign_keys_valid!
        connection.select_value('SELECT COUNT(*) FROM stops')
      end

      test 'GEN-085 with no fixture for the referenced model the records are commented out, and the suite loads' do
        content = generate('Stop', 'vehicle:references', 'name:string')

        assert_equal 0, insert_fixtures('stops')
        assert_match(/^# one:\n#   vehicle: one\n#   name: MyString\n/, content)
        assert_includes content, 'test/fixtures/vehicles.yml'
      end

      test 'GEN-085 uncommented once the referenced records exist, it loads' do
        content = generate('Stop', 'vehicle:references', 'name:string')
        write_fixture('stops', content.gsub(/^# ( *\w+:)/, '\1'))
        write_fixture('vehicles', "one:\n  plate: AA\ntwo:\n  plate: BB\n")

        assert_equal 2, insert_fixtures('stops', 'vehicles')
      end

      test 'GEN-085 with the referenced records in the fixtures, Rails\' own fixture is kept' do
        write_fixture('vehicles', "one:\n  plate: AA\n\ntwo:\n  plate: BB\n")

        assert_match(/^one:\n  vehicle: one\n/, generate('Stop', 'vehicle:references', 'name:string'))
        assert_equal 2, insert_fixtures('stops', 'vehicles')
      end

      test 'GEN-085 a fixture file without those records is not enough' do
        write_fixture('vehicles', "van:\n  plate: AA\n")

        assert_match(/^# one:$/, generate('Stop', 'vehicle:references'))
      end

      test 'GEN-085 a polymorphic, a self or no reference keeps Rails\' own fixture' do
        assert_match(/^one:$/, generate('Remark', 'subject:references{polymorphic}'))
        assert_match(/^one:\n  node: one$/, generate('Node', 'node:references'))
        assert_match(/^one:$/, generate('Tag', 'name:string'))
      end
    end
  end
end
