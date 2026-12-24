require "test_helper"
require "support/check_practices_fixtures"

# `rails thecore:check_practices`: task contract and scope (GEN-054, GEN-055).
# check_practices_checks_test.rb covers Scaffold Files, Models and the locale files' readability
# (GEN-056, GEN-057, GEN-060, GEN-061), check_practices_actions_test.rb the Actions check and `--fix`
# (GEN-058, GEN-059). See support/check_practices_fixtures.rb for the shared helpers.
class Thecore::CheckPracticesTaskTest < ActiveSupport::TestCase
  include CheckPracticesFixtures

  test "GEN-054 violations are printed grouped by file, sorted, and an error exits 1" do
    with_action!
    write_fixture("config/initializers/after_initialize.rb", "# missing marker\n")
    write_fixture("config/initializers/assets.rb", "# missing marker\n")

    status, out = exit_status

    assert_equal 1, status
    after_initialize_path = File.join(DUMMY_ROOT, "config/initializers/after_initialize.rb")
    assets_path = File.join(DUMMY_ROOT, "config/initializers/assets.rb")
    assert_match(/#{Regexp.escape(after_initialize_path)}:\n  \[ERROR\] after_initialize\.rb is missing the `Rails\.application\.configure do` marker/, out)
    assert_match(/#{Regexp.escape(assets_path)}:\n  \[ERROR\] assets\.rb is missing the `Rails\.application\.config\.assets\.precompile` marker/, out)
    files = out.scan(/^(\S.*):$/).flatten
    assert_equal files.sort, files
  end

  test "GEN-054 no violations prints the all-clear and exits 0" do
    status, out = exit_status

    assert_equal 0, status
    assert_equal "✅ No violations found.\n", out
  end

  test "GEN-054 warnings alone are printed and exit 0" do
    with_valid_scaffold_files!
    with_action!
    write_fixture("config/initializers/after_initialize.rb",
                  "Rails.application.configure do\n  config.after_initialize do\n    require Rails.root.join('config', 'root_actions', 'probe_action').to_s\n  end\nend\n")
    write_fixture("app/views/rails_admin/main/probe_action.html.erb", "<p>hand-written</p>\n")
    write_fixture("app/assets/javascripts/rails_admin/actions/probe_action.js", "// hand-written\n")
    write_fixture("app/assets/stylesheets/rails_admin/actions/probe_action.scss", "// hand-written\n")

    status, out = exit_status

    assert_equal 0, status
    assert_match(/\[WARNING\] probe_action: companion view missing 'stylesheet_link_tag' marker/, out)
    assert_match(/\[WARNING\] probe_action: missing locale entry in en\.yml/, out)
    refute_match(/\[ERROR\]/, out)
  end

  test "GEN-054 --json emits the structured violation schema" do
    with_action!
    write_fixture("config/initializers/after_initialize.rb", "# missing marker\n")
    write_fixture("config/initializers/assets.rb", "Rails.application.config.assets.precompile += %w( foo.js )\n")

    status, out = exit_status("--json")

    assert_equal 1, status
    data = JSON.parse(out)
    assert_equal ["violations"], data.keys
    violation = data["violations"].find { |v| v["code"] == "missing_after_initialize_marker" }
    assert_equal %w[file line message severity fixable code], violation.keys
    assert_equal [0, "error", false], violation.values_at("line", "severity", "fixable")
  end

  test "GEN-055 the host app and the ATOMs its bundle uses are scanned by default" do
    build_atom_fixture!("sample_atom")
    with_action!("atoms/sample_atom")
    write_fixture("atoms/sample_atom/config/initializers/assets.rb", "Rails.application.config.assets.precompile += %w( foo.js )\n")

    out = invoke_task

    assert_match(%r{atoms/sample_atom/config/initializers/after_initialize\.rb:\n\s+\[ERROR\] Missing Scaffold File: after_initialize\.rb}, out)
  end

  test "GEN-055 an ATOM of the Workspace the app doesn't bundle is not the app's, unless named" do
    build_atom_fixture!("sample_atom")
    build_atom_fixture!("other_atom", bundled: false)
    with_action!("atoms/other_atom")

    status, out = exit_status

    assert_equal 0, status
    refute_match(/other_atom/, out)
    assert_match(%r{atoms/other_atom/config/initializers/after_initialize\.rb}, invoke_task("--atom=other_atom"))
  end

  test "GEN-055 --atom=NAME scans only that ATOM" do
    build_atom_fixture!("sample_atom")
    with_action!("atoms/sample_atom")
    with_action!

    out = invoke_task("--atom=sample_atom")

    assert_match(%r{atoms/sample_atom/config/initializers/after_initialize\.rb}, out)
    refute_match(%r{^#{Regexp.escape(DUMMY_ROOT.to_s)}/config/}, out)
  end

  test "GEN-055 an unknown --atom aborts with the generators' message and exit 1" do
    status = nil
    out, err = capture_io do
      invoke_with_argv(["--atom=nope"])
    rescue SystemExit => e
      status = e.status
    end

    assert_equal 1, status
    assert_includes out + err, "No ATOM named 'nope' found at #{ATOMS_ROOT}/nope (expected a nope.gemspec or nope.gemspec inside it)."
  end
end
