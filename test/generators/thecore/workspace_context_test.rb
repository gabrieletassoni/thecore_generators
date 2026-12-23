require "test_helper"
require "generators/thecore/workspace_context"
require "tmpdir"
require "fileutils"

class Thecore::Generators::WorkspaceContextTest < ActiveSupport::TestCase
  WC = Thecore::Generators::WorkspaceContext

  setup do
    @tmp = Dir.mktmpdir
    @app_root = File.join(@tmp, "apps", "host_app")
    @atoms = File.join(@tmp, "atoms")
    @atom_dir = File.join(@atoms, "sample_atom")
    FileUtils.mkdir_p(@app_root)
    FileUtils.mkdir_p(File.join(@atom_dir, "app", "models"))
    FileUtils.touch(File.join(@atom_dir, "sample_atom.gemspec"))
  end

  teardown do
    FileUtils.remove_entry(@tmp)
  end

  test "GEN-006 atom_root_of resolves the ATOM root from a cwd nested inside it" do
    nested = File.join(@atom_dir, "app", "models")
    assert_equal @atom_dir, WC.atom_root_of(nested)
  end

  test "GEN-006 atom_root_of resolves the ATOM root from cwd at the ATOM root itself" do
    assert_equal @atom_dir, WC.atom_root_of(@atom_dir)
  end

  test "GEN-006 atom_root_of returns nil for a cwd not under atoms/" do
    assert_nil WC.atom_root_of(@app_root)
  end

  test "GEN-006 atom_root_of returns nil for cwd sitting directly at atoms/ (no specific ATOM)" do
    assert_nil WC.atom_root_of(@atoms)
  end

  test "GEN-008 gemspec_path_for finds the dash-to-underscore variant" do
    dashed_dir = File.join(@atoms, "my-atom")
    FileUtils.mkdir_p(dashed_dir)
    FileUtils.touch(File.join(dashed_dir, "my_atom.gemspec"))

    assert_equal File.join(dashed_dir, "my_atom.gemspec"), WC.gemspec_path_for(dashed_dir)
  end

  test "GEN-008 valid_atom_dir? is false when the directory has no gemspec" do
    no_gemspec_dir = File.join(@atoms, "incomplete_atom")
    FileUtils.mkdir_p(no_gemspec_dir)

    refute WC.valid_atom_dir?(no_gemspec_dir)
  end

  test "GEN-006 atom_dir_for returns nil (host-app context) when cwd is not under atoms/" do
    assert_nil WC.atom_dir_for(cwd: @app_root, app_root: @app_root)
  end

  test "GEN-006 atom_dir_for resolves the ATOM directory from cwd" do
    nested = File.join(@atom_dir, "app", "models")
    assert_equal @atom_dir, WC.atom_dir_for(cwd: nested, app_root: @app_root)
  end

  test "GEN-009 atom_dir_for raises when cwd is under atoms/ but the ATOM has no gemspec" do
    incomplete = File.join(@atoms, "incomplete_atom")
    FileUtils.mkdir_p(incomplete)

    assert_raises(Thor::Error) { WC.atom_dir_for(cwd: incomplete, app_root: @app_root) }
  end

  test "GEN-011 atom_dir_for ignores a cwd-detected ATOM that encloses app_root instead of living inside it" do
    # e.g. this gem at <ws>/atoms/thecore_generators running its tests with a tmp destination_root
    # inside itself: cwd finds the gem as an "ATOM" of another Workspace; files stay in app_root.
    enclosing_atom = File.join(@tmp, "outer_ws", "atoms", "outer_gem")
    FileUtils.mkdir_p(enclosing_atom)
    FileUtils.touch(File.join(enclosing_atom, "outer_gem.gemspec"))
    nested_app_root = File.join(enclosing_atom, "tmp", "generator_test", "model", "apps", "host")
    FileUtils.mkdir_p(nested_app_root)

    assert_nil WC.atom_dir_for(cwd: enclosing_atom, app_root: nested_app_root)
  end

  test "GEN-011 atom_dir_for still resolves a cwd ATOM that is app_root itself" do
    assert_equal @atom_dir, WC.atom_dir_for(cwd: @atom_dir, app_root: @atom_dir)
  end

  test "GEN-007 atom_dir_for with atom_name overrides cwd-based detection" do
    assert_equal @atom_dir, WC.atom_dir_for(cwd: @app_root, app_root: @app_root, atom_name: "sample_atom")
  end

  test "GEN-009 atom_dir_for with an unknown atom_name raises Thor::Error" do
    assert_raises(Thor::Error) do
      WC.atom_dir_for(cwd: @app_root, app_root: @app_root, atom_name: "does_not_exist")
    end
  end

  test "GEN-007 atom_dir_for treats a blank atom_name the same as no override" do
    assert_nil WC.atom_dir_for(cwd: @app_root, app_root: @app_root, atom_name: "")
  end

  test "GEN-008 all_atom_dirs returns every valid ATOM directory, alphabetically, skipping ones with no gemspec" do
    zebra_dir = File.join(@atoms, "zebra_atom")
    FileUtils.mkdir_p(zebra_dir)
    FileUtils.touch(File.join(zebra_dir, "zebra_atom.gemspec"))

    incomplete_dir = File.join(@atoms, "incomplete_atom")
    FileUtils.mkdir_p(incomplete_dir)

    assert_equal [@atom_dir, zebra_dir], WC.all_atom_dirs(@app_root)
  end

  test "GEN-008 all_atom_dirs returns an empty array outside a Workspace or with no atoms/ folder" do
    bare_app_root = File.join(@tmp, "bare_app")
    FileUtils.mkdir_p(bare_app_root)
    assert_equal [], WC.all_atom_dirs(bare_app_root)
  end

  test "GEN-021 model_root_for: the app first, then the first ATOM alphabetically, else nil" do
    other = File.join(@atoms, "a_atom")
    FileUtils.mkdir_p(File.join(other, "app", "models"))
    FileUtils.touch(File.join(other, "a_atom.gemspec"))
    no_gemspec = File.join(@atoms, "0_plain")
    FileUtils.mkdir_p(File.join(no_gemspec, "app", "models"))
    [other, @atom_dir, no_gemspec].each { |dir| FileUtils.touch(File.join(dir, "app", "models", "foo.rb")) }

    assert_equal other, WC.model_root_for(class_name: "Foo", app_root: @app_root)

    FileUtils.mkdir_p(File.join(@app_root, "app", "models"))
    FileUtils.touch(File.join(@app_root, "app", "models", "foo.rb"))
    assert_equal @app_root, WC.model_root_for(class_name: "Foo", app_root: @app_root)

    assert_nil WC.model_root_for(class_name: "Missing", app_root: @app_root)
    FileUtils.touch(File.join(@atom_dir, "app", "models", "tcp_connection.rb"))
    assert_equal @atom_dir, WC.model_root_for(class_name: "TcpConnection", app_root: @app_root)
  end
end
