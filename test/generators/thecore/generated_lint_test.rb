# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'
require 'active_support/testing/stream'
require 'support/redirected_db_migrate_path'
require 'support/whole_repo_lint'
%w[root_action member_action collection_action model migration].each do |kind|
  require "generators/thecore/#{kind}/#{kind}_generator"
end

# An app and an ATOM pass the ATOM CI line's cops, whole, after every action, model and migration generator
# (GEN-084), linted with this suite's rubocop (the line's versions) on the gem's copy of the line's base.
module Thecore
  module Generators
    class GeneratedLintTest < ActiveSupport::TestCase
      include ActiveSupport::Testing::Stream
      include RedirectedDbMigratePath
      include WholeRepoLint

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

      attr_reader :destination_root, :workspace

      # Before RedirectedDbMigratePath's own setup, which reads destination_root.
      setup prepend: true do
        @workspace = Dir.mktmpdir('thecore_generators_lint')
        @destination_root = File.join(@workspace, 'apps', 'shop')
        write('config/application.rb', APPLICATION)
      end
      teardown { FileUtils.rm_rf(@workspace) }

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

      # What the generators are run with. A long name: the lines that hold it twice must still fit. `vehicle` is
      # the model of the repo itself that the others refer to, so the first Stop registers a concern (ADR 0020).
      def runs
        actions = [RootActionGenerator, MemberActionGenerator, CollectionActionGenerator].flat_map do |generator|
          kind = generator.name.demodulize.underscore.delete_suffix('_generator')
          [[generator, "ping_#{kind}"], [generator, "recompute_the_monthly_#{kind}"]]
        end
        models = [%w[Vehicle name:string],
                  %w[Stop vehicle:references name:string --with-api-concern --with-admin-concern], %w[Blank],
                  %w[Depot::Gate vehicle:references --with-api-concern --with-admin-concern], %w[Depot::Lane]]
        actions + models.map { |args| [ModelGenerator, *args, '--non-interactive'] } +
          [[MigrationGenerator, 'AddVehicleToTrips', 'vehicle:references', '--non-interactive']]
      end

      test 'GEN-084 a new app passes the line\'s cops after each generator, the whole repo, without rubocop -A' do
        new_app

        assert_stays_lint_clean(:app, destination_root)
      end

      test 'GEN-084 a new ATOM passes the line\'s cops after each generator, the whole repo, without rubocop -A' do
        atom = new_atom

        assert_stays_lint_clean(:atom, atom, '--atom=tcp_debugger')
        assert_match(/Vehicle\.include TcpDebuggerConcernVehicle/, File.read("#{atom}/lib/tcp_debugger/engine.rb"))
      end

      test 'GEN-084 an engine without a comment, as older ATOMs have, gets one with its first registration' do
        atom = new_atom
        engine = "#{atom}/lib/tcp_debugger/engine.rb"
        File.write(engine, File.read(engine).gsub(/^  #.*\n/, ''))

        assert_stays_lint_clean(:atom, atom, '--atom=tcp_debugger',
                                runs: [[ModelGenerator, 'Vehicle'],
                                       [ModelGenerator, 'Stop', 'vehicle:references', '--non-interactive']])
        assert_match(/^  # .+\n  class Engine < ::Rails::Engine\n    # Concerns/, File.read(engine))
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
