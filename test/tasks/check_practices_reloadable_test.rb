# frozen_string_literal: true

require 'test_helper'
require 'support/check_practices_fixtures'
require 'open3'

# The reloadable classes check (GEN-072, GEN-073): what extends a class once at boot, from
# `after_initialize`, is lost at the first development code reload (private ticket 7868).
module Thecore
  class CheckPracticesReloadableTest < ActiveSupport::TestCase # rubocop:disable Metrics/ClassLength
    include CheckPracticesFixtures

    SCRIPT = File.expand_path('../../lib/thecore_generators/reloadable_extensions.rb', __dir__)

    test 'GEN-072 extending a class inside after_initialize is a blocking violation, with its line' do
      write_fixture('config/initializers/concerns_fixture.rb', <<~RUBY)
        Rails.application.configure do
          config.after_initialize do
            User.include UserConcern
            Item.send(:include, ItemConcern)
            Endpoints::Report.class_eval do
              def pdf; end
            end
            [Pick, Location].each { |model| model.prepend ShelfConcern }
          end
        end
      RUBY

      status, out = exit_status('--json')
      violations = JSON.parse(out)['violations']

      assert_equal 1, status
      assert_equal([[3, 'User.include'], [4, 'Item.include'],
                    [5, 'Endpoints::Report.class_eval'], [8, 'model.prepend']],
                   violations.map { |v| [v['line'], v['message'][/\A\S+/]] })
      assert_equal([['error', false, 'extension_in_after_initialize']],
                   violations.map { |v| v.values_at('severity', 'fixable', 'code') }.uniq)
      assert(violations.all? { |v| v['message'].include?('to_prepare') })
    end

    test 'GEN-072 every form of the same extension is found' do
      ['User.prepend(Module.new { def x; end })',
       '{ User => UserConcern }.each { |klass, concern| klass.include concern }',
       'User.include(*CONCERNS)', 'User.send("include", UserConcern)', 'User.define_singleton_method(:x) { 1 }',
       'User.define_method(:x) { 1 }', 'User.singleton_class.prepend Finder', 'User.instance_eval { def x; end }',
       'class ::User; include UserConcern; end', '"User".constantize.include(UserConcern)'].each do |line|
        assert_equal 1, scan("config.after_initialize do\n  #{line}\nend\n").size, line
      end
      assert_equal 1, scan("ActiveSupport.on_load(:after_initialize) { User.include X }\n").size
    end

    test 'GEN-072 what only looks like an extension is left alone' do
      ["config.after_initialize do\n  ThecoreSettings::Setting.class_eval { self.include X }\nend\n",
       "config.after_initialize do\n  ThecoreSettings::Setting.singleton_class.prepend X\nend\n",
       "config.after_initialize do\n  names.prepend(first)\n  path.prepend('/app')\nend\n",
       "class User < ApplicationRecord\n  after_initialize do\n    self.extend(Special)\n  end\nend\n"].each do |source|
        assert_empty scan(source), source
      end
    end

    test 'GEN-072 a file that cannot be parsed is a violation, a generator template is not read' do
      source = "<% if x %>\nconfig.after_initialize do\n<% end %>\n"
      write_fixture('lib/generators/probe/templates/probe.rb', source)
      assert_equal "✅ No violations found.\n", invoke_task

      path = write_fixture('lib/broken_probe.rb', source)
      violations = JSON.parse(invoke_task('--json'))['violations']
      assert_equal([[path, 'unreadable_ruby_file', 'error']],
                   violations.map { |v| v.values_at('file', 'code', 'severity') })
    end

    test 'GEN-072 to_prepare, one-off boot work and ThecoreSettings::Setting are fine' do
      write_fixture('config/initializers/concerns_fixture.rb', <<~RUBY)
        Rails.application.configure do
          config.to_prepare { User.include UserConcern }
          config.after_initialize do
            # User.include Commented
            require 'root_actions/check_items'
            ThecoreUiRailsAdmin.configure_rails_admin { |config| config.include_all_fields }
            ThecoreSettings::Setting.include SettingConcern
            ::ThecoreSettings::Setting.class_eval { def probe; end }
            Rails.logger.info 'x' if User.included_modules.include?(UserConcern)
          end
        end
      RUBY

      assert_equal "✅ No violations found.\n", invoke_task
    end

    test 'GEN-072 every Ruby source of a root is read, an ATOM under its own name' do
      build_atom_fixture!('sample_atom')
      source = "Rails.application.config.after_initialize do\n  User.include UserConcern\nend\n"
      engine = write_fixture('vendor/submodules/sample_atom/lib/sample_atom/engine.rb', source)
      write_fixture('vendor/submodules/sample_atom/test/dummy/config/initializers/probe.rb', source)

      violations = JSON.parse(invoke_task('--json', '--atom=sample_atom'))['violations']

      assert_equal([engine], violations.pluck('file'))
    end

    test 'GEN-073 the check runs alone, without Rails nor a bundle, on a directory' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, 'config/initializers'))
        path = File.join(dir, 'config/initializers/after_initialize.rb')
        File.write(path, "Rails.application.config.after_initialize do\n  User.include UserConcern\nend\n")
        out, status = run_alone(dir)
        assert_equal 1, status.exitstatus, out
        assert_includes out, 'config/initializers/after_initialize.rb:2: User.include'

        File.write(path, "Rails.application.config.to_prepare do\n  User.include UserConcern\nend\n")
        out, status = run_alone(dir)
        assert_equal [0, "No class extended from after_initialize.\n"], [status.exitstatus, out]
      end
    end

    test 'GEN-073 a file Ruby cannot parse, or a missing directory, fails rather than passing unread' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, 'lib'))
        File.write(File.join(dir, 'lib/broken.rb'), "class Broken\n  after_initialize :x\n")
        out, status = run_alone(dir)
        assert_equal 2, status.exitstatus, out
        assert_includes out, 'lib/broken.rb'

        assert_equal 2, run_alone(File.join(dir, 'missing')).last.exitstatus
      end
    end

    private

    # The offences of a source read on its own.
    def scan(source)
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'probe.rb')
        File.write(path, source)
        Thecore::ReloadableExtensions.scan_file(path)
      end
    end

    def run_alone(dir)
      Bundler.with_unbundled_env { Open3.capture2e('ruby', '--disable=rubyopt', SCRIPT, dir) }
    end
  end
end
