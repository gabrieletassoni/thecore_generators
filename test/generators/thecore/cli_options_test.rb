# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'tmpdir'
require 'generators/thecore/model/model_generator'
require 'generators/thecore/root_action/root_action_generator'
require 'generators/thecore/member_action/member_action_generator'
require 'generators/thecore/collection_action/collection_action_generator'
require 'thecore_generators/check_practices'
require 'support/exit_status'

# Options every caller passes (#34): unknown ones are ignored, `--non-interactive` is declared on
# the action generators, `--atom` takes only a plain ATOM name.
module Thecore
  module Generators
    class CliOptionsTest < ActiveSupport::TestCase
      include ExitStatus

      ACTION_GENERATORS = [
        Thecore::Generators::RootActionGenerator,
        Thecore::Generators::MemberActionGenerator,
        Thecore::Generators::CollectionActionGenerator
      ].freeze

      setup do
        # A host app of a Thecore Workspace: <ws>/apps/host, its ATOMs under <ws>/atoms.
        @ws = Dir.mktmpdir('thecore_generators_cli_options')
        @root = File.join(@ws, 'apps', 'host')
        FileUtils.mkdir_p(@root)
        @original_db_migrate = Rails.application.config.paths['db/migrate'].to_ary.dup
        Rails.application.config.paths['db/migrate'] = File.join(@root, 'db', 'migrate')
      end

      teardown do
        Rails.application.config.paths['db/migrate'] = @original_db_migrate
        FileUtils.rm_rf(@ws)
      end

      def quietly_start(klass, args)
        capture(:stdout) { klass.start(args, destination_root: @root) }
      end

      test 'GEN-014 an unknown option is ignored and the model is generated' do
        quietly_start(Thecore::Generators::ModelGenerator, ['Foo2', 'name:string', '--bogus-flag', '--non-interactive'])

        assert File.exist?(File.join(@root, 'app/models/foo2.rb'))
        assert_equal 1, Dir[File.join(@root, 'db/migrate/*_create_foo2s.rb')].size
      end

      test 'GEN-014 the action generators declare --non-interactive as a no-op and generate with it' do
        ACTION_GENERATORS.each do |klass|
          option = klass.class_options[:non_interactive]
          assert option, "#{klass} declares no --non-interactive"
          assert_equal :boolean, option.type
          assert_match(/never prompts/, option.description)
        end

        quietly_start(Thecore::Generators::RootActionGenerator, ['probe_x', '--non-interactive'])
        assert File.exist?(File.join(@root, 'config/root_actions/probe_x.rb'))
      end

      test 'GEN-010 an --atom value with path segments is refused even when it reaches a gemspec, exit 1' do
        FileUtils.mkdir_p(File.join(@ws, 'atoms'))
        FileUtils.mkdir_p(File.join(@ws, 'outside'))
        FileUtils.touch(File.join(@ws, 'outside', 'outside.gemspec'))

        status, stderr = start_and_capture_exit(Thecore::Generators::ModelGenerator, ['Thing3', '--atom=../outside'],
                                                destination_root: @root)

        assert_equal 1, status
        assert_includes stderr, "No ATOM named '../outside' found at #{@ws}/atoms/../outside"
        assert_not File.exist?(File.join(@ws, 'outside', 'app')),
                   "nothing may be written outside the Workspace's atoms/"
      end

      test 'GEN-079 a model generated for an ATOM worktree lands and is wired there, under the gem\'s name' do
        worktree = File.join(@ws, 'worktrees', 'my_atom-42')
        [worktree, File.join(@ws, 'atoms', 'my_atom')].each do |dir|
          FileUtils.mkdir_p([File.join(dir, 'app', 'models'), File.join(dir, 'lib', 'my_atom')])
          FileUtils.touch([File.join(dir, 'my_atom.gemspec'), File.join(dir, 'app', 'models', 'foo.rb')])
          File.write(File.join(dir, 'lib', 'my_atom', 'engine.rb'),
                     "module MyAtom\n  class Engine < ::Rails::Engine\n  end\nend\n")
        end

        output = quietly_start(Thecore::Generators::ModelGenerator,
                               ['Bar', 'foo:references', '--atom=my_atom-42', '--non-interactive'])

        assert File.exist?(File.join(worktree, 'app/models/bar.rb')), output
        assert_match(/initializer .my_atom\.model_concerns./, File.read(File.join(worktree, 'lib/my_atom/engine.rb')))
        assert_no_match(/Cross-boundary/, output)
        assert_not File.exist?(File.join(@ws, 'atoms', 'my_atom', 'app', 'models', 'bar.rb'))
      end

      test 'GEN-010 only plain names resolve: WorkspaceContext and check_practices refuse the others' do
        %w[../x a/b .hidden /abs].each do |name|
          assert_raises(Thor::Error, name) do
            Thecore::Generators::WorkspaceContext.atom_dir_for(cwd: nil, app_root: @root, atom_name: name)
          end
          assert_raises(Thor::Error, name) { Thecore::CheckPractices.run(app_root: @root, atom_name: name) }
        end

        FileUtils.mkdir_p(File.join(@ws, 'atoms', 'thecore-example-overrides'))
        FileUtils.touch(File.join(@ws, 'atoms', 'thecore-example-overrides', 'thecore_example_overrides.gemspec'))
        assert_equal File.join(@ws, 'atoms', 'thecore-example-overrides'),
                     Thecore::Generators::WorkspaceContext.atom_dir_for(cwd: nil, app_root: @root,
                                                                        atom_name: 'thecore-example-overrides')
      end
    end
  end
end
