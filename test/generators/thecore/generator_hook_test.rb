# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/model/model_generator'
require 'generators/thecore/migration/migration_generator'
require 'support/redirected_db_migrate_path'

# The `:thecore` ORM hook itself (GEN-001, GEN-002, GEN-012): plain `rails generate model`/`migration`
# resolve to Thecore's generators, which keep everything else ActiveRecord's.
module Thecore
  module Generators
    class GeneratorHookTest < Rails::Generators::TestCase
      include RedirectedDbMigratePath

      tests Thecore::Generators::ModelGenerator
      destination File.expand_path('../../../tmp/generator_test/generator_hook', __dir__)

      setup :prepare_destination

      test "GEN-001 plain model and migration generators resolve to Thecore's through the :thecore ORM" do
        assert_equal :thecore, Rails.application.config.generators.options[:rails][:orm]
        assert_equal Thecore::Generators::ModelGenerator, Rails::Generators.find_by_namespace('model', 'thecore')
        assert_equal Thecore::Generators::MigrationGenerator,
                     Rails::Generators.find_by_namespace('migration', 'thecore')

        run_generator ['Foo', 'name:string']
        assert_file 'test/fixtures/foos.yml'
      end

      test 'GEN-002 the help hides thecore:model and thecore:migration, the thecore: generators stay listed' do
        hidden = Rails::Generators.hidden_namespaces
        assert_includes hidden, 'thecore:model'
        assert_includes hidden, 'thecore:migration'
        %w[thecore:atom thecore:root_action thecore:member_action thecore:collection_action].each do |namespace|
          assert_not_includes hidden, namespace
        end
      end

      test "GEN-012 everything else is ActiveRecord's: same model code, --no-migration writes no migration" do
        run_generator ['Rec', 'note:string', '--no-migration']

        assert_no_migration 'db/migrate/create_recs.rb'
        assert_file 'app/models/rec.rb' do |content|
          assert_equal "class Rec < ApplicationRecord\nend\n", content.lines.grep_v(/^\s*(#|$)/).join
        end
        assert_file 'test/models/rec_test.rb', /class RecTest < ActiveSupport::TestCase/
      end
    end
  end
end
