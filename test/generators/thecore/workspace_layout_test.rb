# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/workspace_context'
require 'tmpdir'
require 'fileutils'

# Where WorkspaceContext looks for ATOMs: the Thecore Workspace's atoms/ folder, next to apps/ and
# worktrees/ (thecore_generators#57).
module Thecore
  module Generators
    class WorkspaceLayoutTest < ActiveSupport::TestCase
      WC = Thecore::Generators::WorkspaceContext

      setup { @tmp = Dir.mktmpdir }
      teardown { FileUtils.remove_entry(@tmp) }

      test "GEN-074 atoms_dir is the Workspace's atoms/ for an app under apps/ or worktrees/, else nil" do
        atoms = File.join(@tmp, 'atoms')

        assert_equal atoms, WC.atoms_dir(File.join(@tmp, 'apps', 'host_app'))
        assert_equal atoms, WC.atoms_dir(File.join(@tmp, 'worktrees', 'host_app-42-fix'))
        assert_nil WC.atoms_dir(File.join(@tmp, 'host_app'))
        assert_nil WC.atoms_dir(File.join(@tmp, 'vendor', 'submodules', 'x'))
        assert_equal [], WC.all_atom_dirs(File.join(@tmp, 'apps', 'host_app')), 'expected none without atoms/'
      end

      # A Workspace with the app host_app, the ATOM my_atom and the ATOM's worktree my-atom-42-fix.
      def build_workspace
        host = File.join(@tmp, 'apps', 'host_app')
        worktree = File.join(@tmp, 'worktrees', 'my-atom-42-fix')
        FileUtils.mkdir_p(host)
        [worktree, File.join(@tmp, 'atoms', 'my_atom')].each do |dir|
          FileUtils.mkdir_p(File.join(dir, 'app', 'models'))
          FileUtils.touch(File.join(dir, 'my_atom.gemspec'))
        end
        [host, worktree]
      end

      test 'GEN-079 an ATOM worktree is a target by name and from the working directory' do
        host, worktree = build_workspace

        assert_equal worktree, WC.atom_dir_for(cwd: host, app_root: host, atom_name: 'my-atom-42-fix')
        assert_equal worktree, WC.atom_dir_for(cwd: File.join(worktree, 'app', 'models'), app_root: host)
        assert_equal 'my_atom', WC.gem_name_of(worktree)
        assert_equal [File.join(@tmp, 'atoms', 'my_atom')], WC.all_atom_dirs(host), 'expected only the atoms/ checkout'
      end

      test 'GEN-079 an app worktree is no ATOM, and neither is a worktree of another Workspace' do
        host, worktree = build_workspace
        app_worktree = File.join(@tmp, 'worktrees', 'host_app-7')
        FileUtils.mkdir_p(File.join(app_worktree, 'config'))
        assert_nil WC.atom_dir_for(cwd: app_worktree, app_root: app_worktree)
        FileUtils.touch(File.join(app_worktree, 'config', 'application.rb'))
        FileUtils.touch(File.join(app_worktree, 'odd.gemspec'))
        assert_nil WC.atom_dir_for(cwd: app_worktree, app_root: app_worktree)
        assert_raises(Thor::Error) { WC.atom_dir_for(cwd: host, app_root: host, atom_name: 'host_app-7') }

        other = File.join(@tmp, 'other_ws', 'apps', 'host_app')
        assert_nil WC.atom_dir_for(cwd: worktree, app_root: other)
      end

      test 'GEN-079 a model of the worktree is found there, not in the atoms/ checkout' do
        host, worktree = build_workspace
        checkout = File.join(@tmp, 'atoms', 'my_atom')
        [worktree, checkout].each { |dir| FileUtils.touch(File.join(dir, 'app/models/foo.rb')) }

        assert_equal worktree, WC.model_root_for(class_name: 'Foo', app_root: host, atom_dir: worktree)
        assert_equal checkout, WC.model_root_for(class_name: 'Foo', app_root: host)
      end

      test 'GEN-074 a named ATOM outside a Workspace is refused with the layout it needs' do
        lone_app = File.join(@tmp, 'lone_app')

        error = assert_raises(Thor::Error) { WC.atom_dir_for(cwd: lone_app, app_root: lone_app, atom_name: 'sample_atom') }

        assert_equal "No ATOM named 'sample_atom': #{lone_app} is not a host app of a Thecore Workspace " \
                     '(<workspace>/apps/<app> or <workspace>/worktrees/<name>), so there is no atoms/ folder.',
                     error.message
      end
    end
  end
end
