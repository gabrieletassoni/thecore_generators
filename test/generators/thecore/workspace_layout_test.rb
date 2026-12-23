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
