# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'tmpdir'
require 'generators/thecore/root_action/root_action_generator'
require 'generators/thecore/member_action/member_action_generator'
require 'generators/thecore/collection_action/collection_action_generator'
require 'support/exit_status'

# What the action generators write into their target (GEN-034, #39) and which targets they accept
# (GEN-035, #40).
module Thecore
  module Generators
    class ActionTargetsTest < ActiveSupport::TestCase
      include ExitStatus

      GENERATORS = [
        Thecore::Generators::RootActionGenerator,
        Thecore::Generators::MemberActionGenerator,
        Thecore::Generators::CollectionActionGenerator
      ].freeze

      # A host app of a Thecore Workspace: <ws>/apps/host, its ATOMs under <ws>/atoms.
      setup do
        @ws = Dir.mktmpdir('thecore_generators_action_targets')
        @root = File.join(@ws, 'apps', 'host')
        FileUtils.mkdir_p(@root)
      end
      teardown { FileUtils.rm_rf(@ws) }

      def atom_dir(name = 'plain_atom')
        File.join(@ws, 'atoms', name)
      end

      def build_atom!(gemspec_body, name = 'plain_atom')
        FileUtils.mkdir_p(atom_dir(name))
        File.write(File.join(atom_dir(name), "#{name}.gemspec"), gemspec_body)
      end

      def gemspec(*dependencies)
        lines = dependencies.map { |dep| %(  spec.add_dependency "#{dep}", "~> 3.0"\n) }.join
        %(Gem::Specification.new do |spec|\n  spec.name = "plain_atom"\n#{lines}end\n)
      end

      test "GEN-034 the starter JS writes the server's message with textContent, never innerHTML" do
        GENERATORS.each do |klass|
          capture(:stdout) { klass.start(["ping_#{klass.name.demodulize.underscore}"], destination_root: @root) }
        end

        js_files = Dir[File.join(@root, 'app/assets/javascripts/rails_admin/actions/*.js')]
        assert_equal 3, js_files.size
        js_files.each do |path|
          content = File.read(path)
          name = File.basename(path, '.js')
          assert_no_match(/innerHTML/, content, path)
          assert_includes content, %(document.getElementById('#{name}-response').textContent = data["message"];)
          assert_match(/document\.getElementById\('#{name}-response'\)\.textContent = (data|response)\.message;/,
                       content)
          assert_includes content, "document.addEventListener('turbo:load', "
          assert_includes content, 'App.cable.subscriptions.create("ActivityLogChannel"'
          assert_includes content, 'this.dataset.url'
        end
      end

      test "GEN-035 in an ATOM whose gemspec doesn't depend on thecore_ui_rails_admin the generators stop, exit 1" do
        build_atom!(gemspec('rails'))

        GENERATORS.each do |klass|
          status, stderr = start_and_capture_exit(klass, ['ping', '--atom=plain_atom'], destination_root: @root)

          assert_equal 1, status, klass.name
          expected = "plain_atom doesn't depend on thecore_ui_rails_admin, which a RailsAdmin action needs at " \
                     'boot (RailsAdmin and the asset pipeline): add `spec.add_dependency "thecore_ui_rails_admin"` ' \
                     "to #{atom_dir}/plain_atom.gemspec (or create the ATOM with --with=thecore_ui_rails_admin) first."
          assert_includes stderr, expected
        end
        assert_equal ['plain_atom.gemspec'], Dir.children(atom_dir)
      end

      test 'GEN-035 a direct or a lockfile-resolved dependency on thecore_ui_rails_admin is enough' do
        build_atom!(gemspec('thecore_ui_rails_admin'))
        capture(:stdout) { Thecore::Generators::RootActionGenerator.start(['ping', '--atom=plain_atom'], destination_root: @root) }
        assert File.exist?(File.join(atom_dir, 'lib/root_actions/ping.rb'))

        build_atom!(gemspec('thecore_example_overrides'), 'indirect_atom')
        File.write(File.join(@root, 'Gemfile.lock'), <<~LOCK)
          GEM
            remote: https://rubygems.org/
            specs:
              thecore_example_overrides (3.2.0)
                thecore_ui_rails_admin (~> 3.10)
              thecore_ui_rails_admin (3.11.0)

          PLATFORMS
            ruby

          DEPENDENCIES
            thecore_example_overrides

          BUNDLED WITH
             2.5.23
        LOCK
        capture(:stdout) { Thecore::Generators::MemberActionGenerator.start(['ping', '--atom=indirect_atom'], destination_root: @root) }
        assert File.exist?(File.join(atom_dir('indirect_atom'), 'lib/member_actions/ping.rb'))
      end

      test 'GEN-035 the host app is not checked' do
        capture(:stdout) { Thecore::Generators::CollectionActionGenerator.start(['ping'], destination_root: @root) }

        assert File.exist?(File.join(@root, 'config/collection_actions/ping.rb'))
      end
    end
  end
end
