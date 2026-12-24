# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'tmpdir'
require 'active_support/testing/stream'
require 'generators/thecore/line_rubocop'
require 'support/redirected_db_migrate_path'
%w[root_action member_action collection_action model migration].each do |kind|
  require "generators/thecore/#{kind}/#{kind}_generator"
end

# Every file the action, model and migration generators write passes the ATOM CI line's cops (GEN-084),
# linted with this suite's rubocop (the line's versions) on the gem's copy of the line's base.
module Thecore
  module Generators
    class GeneratedLintTest < ActiveSupport::TestCase
      include ActiveSupport::Testing::Stream
      include RedirectedDbMigratePath

      APPLICATION = <<~RUBY
        # frozen_string_literal: true

        module Shop
          # The app.
          class Application < Rails::Application
            config.load_defaults 8.1
          end
        end
      RUBY
      # As the releases before 3.24.0 wrote them.
      OLD_AFTER_INITIALIZE = <<~RUBY
        Rails.application.configure do
            config.after_initialize do
                require Rails.root.join('config', 'root_actions', 'ping_root_action').to_s
            end
        end
      RUBY
      OLD_ASSETS = 'Rails.application.config.assets.precompile += %w( rails_admin/actions/ping_root_action.js ' \
                   "rails_admin/actions/ping_root_action.css )\n"

      attr_reader :destination_root

      # Before RedirectedDbMigratePath's own setup, which reads destination_root.
      setup prepend: true do
        @destination_root = Dir.mktmpdir('thecore_generators_lint')
        write('config/application.rb', APPLICATION)
        write('app/models/vehicle.rb', "# frozen_string_literal: true\n\nclass Vehicle < ApplicationRecord\nend\n")
      end
      teardown { FileUtils.rm_rf(@destination_root) }

      def write(path, content)
        full_path = File.join(destination_root, path)
        FileUtils.mkdir_p(File.dirname(full_path))
        File.write(full_path, content)
      end

      def read(path)
        File.read(File.join(destination_root, path))
      end

      def initializers
        %w[after_initialize assets].map { |name| read("config/initializers/#{name}.rb") }
      end

      def start(generator, *args)
        generator.start(args, destination_root: destination_root)
      end

      # A long name: the lines that hold it twice must still fit.
      def generate_everything
        capture(:stdout) do
          [RootActionGenerator, MemberActionGenerator, CollectionActionGenerator].each do |generator|
            kind = generator.name.demodulize.underscore.delete_suffix('_generator')
            start(generator, "ping_#{kind}")
            start(generator, "recompute_the_monthly_#{kind}")
          end
          generate_models
        end
      end

      def generate_models
        [%w[Stop vehicle:references name:string --with-api-concern --with-admin-concern], %w[Blank],
         %w[Depot::Gate vehicle:references --with-api-concern --with-admin-concern], %w[Depot::Lane]].each do |args|
          start(ModelGenerator, *args, '--non-interactive')
        end
        start(MigrationGenerator, 'AddVehicleToTrips', 'vehicle:references', '--non-interactive')
      end

      def rubocop(arguments)
        Open3.capture2e({ 'BUNDLE_GEMFILE' => Bundler.default_gemfile.to_s }, "bundle exec rubocop #{arguments}",
                        chdir: destination_root)
      end

      test 'GEN-084 every file the generators write passes the line\'s cops as written, without rubocop -A' do
        generate_everything

        output, status = LineRubocop.autocorrect(:app) { |arguments| rubocop(arguments.sub('-A ', '')) }

        assert status.success?, output
      end

      test 'GEN-084 what an older release wrote, rewritten by rubocop -A, is recognised: no line is repeated' do
        write('config/initializers/after_initialize.rb', OLD_AFTER_INITIALIZE)
        write('config/initializers/assets.rb', OLD_ASSETS)
        2.times do
          before = initializers
          capture(:stdout) { start(RootActionGenerator, 'ping_root_action', '--force') }
          assert_equal before, initializers

          LineRubocop.autocorrect(:app) { |arguments| rubocop(arguments) }
        end
        assert_includes read('config/initializers/after_initialize.rb'), "'config/root_actions/ping_root_action'"
      end

      test 'GEN-084 a namespace that is a class keeps the compact form, which does not reopen it as a module' do
        write('app/models/depot.rb', "class Depot < ApplicationRecord\nend\n")
        capture(:stdout) { start(ModelGenerator, 'Depot::Gate', 'name:string') }

        assert_match(/^class Depot::Gate < ApplicationRecord$/, read('app/models/depot/gate.rb'))
        assert_equal "class Depot < ApplicationRecord\nend\n", read('app/models/depot.rb')
      end
    end
  end
end
